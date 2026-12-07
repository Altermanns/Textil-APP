# Informe Técnico: Despliegue Progresivo de Textil-APP con Argo Rollouts en Kubernetes (Canary, Blue-Green y Rollback)

---

## Datos Generales

- **Tema:** Implementación de Despliegue Progresivo (*Progressive Delivery*) utilizando Argo Rollouts en Kubernetes (Canary y Blue-Green) sobre la aplicación **Textil-APP (Texcore)**
- **Estudiante:** `[TU NOMBRE COMPLETO]`
- **Asignatura:** `[NOMBRE DE LA ASIGNATURA]`
- **Fecha:** `[FECHA DE ENTREGA]`
- **Herramientas Utilizadas:** Docker Desktop, Minikube, Kubernetes (`kubectl`), Argo Rollouts (`argoproj.io/v1alpha1`), plugin `kubectl-argo-rollouts`, Django 5.2 + Gunicorn, GitHub
- **Repositorio Público de Git:** `[INSERTAR_LINK_DE_TU_REPOSITORIO_PUBLICO_AQUI]`
- **Ruta de Manifiestos en el Repositorio:** `k8s-rollouts/` (`k8s-rollouts/canary/` y `k8s-rollouts/blue-green/`)

---

## 1. Introducción

En entornos productivos modernos, actualizar una aplicación reemplazando todos sus contenedores de golpe representa un riesgo alto: si la nueva versión contiene un error lógico o un fallo HTTP 500, el 100% de los usuarios se ve afectado de inmediato. Aunque el recurso `Deployment` nativo de Kubernetes ofrece actualizaciones `RollingUpdate`, carece de control fino sobre porcentajes exactos de tráfico, pausas controladas para validación humana, promoción manual y entornos paralelos de previsualización.

Para resolver esta limitación se implementa **Despliegue Progresivo (*Progressive Delivery*)** sobre **Textil-APP (Texcore)** mediante **Argo Rollouts**, sustituyendo el `Deployment` por el recurso personalizado **`Rollout`**. Esto permite liberar nuevas versiones de **Textil-APP** de manera gradual (**Canary** en incrementos del **20%**) o mediante entornos paralelos (**Blue-Green**), monitoreando el tráfico real en vivo desde el propio navegador y ejecutando un **Rollback** inmediato ante fallos simulados.

---

## 2. Objetivos

### Objetivo General
Implementar, ejecutar y validar un mecanismo de despliegue progresivo en Kubernetes mediante **Argo Rollouts** sobre **Textil-APP**, aplicando las estrategias **Canary** y **Blue-Green** con imágenes diferenciadas, pausas de validación, promoción manual y recuperación controlada ante fallos (*Rollback*).

### Objetivos Específicos
1. Sustituir el recurso tradicional `Deployment` por el recurso personalizado `Rollout` (`argoproj.io/v1alpha1`).
2. Construir **imágenes Docker diferenciadas** de Textil-APP para cada versión: **`textil-app:v1`** (azul — estable), **`textil-app:v2`** (verde — nueva versión) y **`textil-app:v3-error`** (rojo — fallo HTTP 500 simulado).
3. Configurar una estrategia **Canary** con 5 réplicas e incrementos progresivos del **20%** (`20% → 40% → 60% → 80% → 100%`), incorporando pausas temporizadas (`duration: 60s`) y pausas de **promoción manual** (`pause: {}`).
4. Implementar una estrategia **Blue-Green** con servicios independientes (`activeService` y `previewService`) y promoción manual obligatoria (`autoPromotionEnabled: false`).
5. Simular un incidente crítico en producción (`textil-app:v3-error` generando errores HTTP 500 en el 20% del tráfico) y demostrar la ejecución de un **Rollback** (`abort` + `undo`) para restaurar el 100% de la versión estable.

---

## 3. Marco Teórico y Matriz de Cumplimiento

### 3.1. Comparativa: `Deployment` vs `Rollout` y `Canary` vs `Blue-Green`

| Característica | Deployment Nativo (`apps/v1`) | Argo Rollout — Canary | Argo Rollout — Blue-Green |
| :--- | :--- | :--- | :--- |
| **Control de tráfico gradual** | No (reemplazo automático continuo) | Sí, en incrementos exactos (20% en 20%) | Cambio instantáneo del 100% del tráfico |
| **Pausas entre etapas** | No | Sí, temporizadas (`duration: 60s`) e indefinidas (`pause: {}`) | Sí, mediante `autoPromotionEnabled: false` |
| **Entorno de previsualización** | No | Subconjunto de tráfico real (20%) | Servicio `preview` dedicado antes de pasar a `active` |
| **Promoción manual** | No | Sí (`kubectl argo rollouts promote`) | Sí (`kubectl argo rollouts promote`) |
| **Rollback controlado** | Básico (`rollout undo`) | Inmediato (`abort` + `undo`) limitando el impacto al 20% | Instantáneo regresando el servicio `active` a v1 |

### 3.2. Verificación de Condiciones Obligatorias

| Condición Obligatoria | Implementación en Textil-APP | Archivo |
| :--- | :--- | :--- |
| Utilizar `Rollout` en lugar de `Deployment` | `apiVersion: argoproj.io/v1alpha1`, `kind: Rollout` | `rollout-canary.yml` y `rollout-bluegreen.yml` |
| Estrategia Canary con incrementos del 20% | `replicas: 5` con pasos `setWeight: 20, 40, 60, 80` (1 Pod = 20%) | `k8s-rollouts/canary/rollout-canary.yml` |
| Pausas entre etapas con duración de validación | `pause: { duration: 60s }` en 40% y 80% | `k8s-rollouts/canary/rollout-canary.yml` |
| Mecanismo de promoción manual | `pause: {}` en 20% y 60% (Canary) + `autoPromotionEnabled: false` (Blue-Green) | Ambos Rollouts |
| Imágenes diferenciadas para v1 y v2 | `textil-app:v1` (Azul), `textil-app:v2` (Verde), `textil-app:v3-error` (Rojo HTTP 500) | `Dockerfile` (`ARG APP_VERSION`) |
| Demostración de Rollback ante problema simulado | Liberación de `textil-app:v3-error` (errores HTTP 500 en 20%) + `abort` y `undo` | Paso 6 de este informe |

---

## 4. Diseño y Configuración de los Manifiestos

### 4.1. Arquitectura de Despliegue Progresivo sobre Textil-APP

```mermaid
graph LR
    S["Service: rollout-canary-service (:30100)"] -->|"80% -> 60% -> 40% -> 20%"| V1["Pods textil-app:v1 (Azul)"]
    S -->|"20% -> 40% -> 60% -> 80% -> 100%"| V2["Pods textil-app:v2 (Verde)"]
    AR["Argo Rollouts Controller"] -->|"Pausas + Promoción Manual / Rollback"| V1
    AR -->|"Pausas + Promoción Manual / Rollback"| V2
```

```mermaid
graph TD
    A["Active Service (:30200) - Producción"] -->|"textil-app:v1 (Azul)"| RS1["ReplicaSet v1"]
    P["Preview Service (:30201) - Validación"] -->|"textil-app:v2 (Verde)"| RS2["ReplicaSet v2"]
    AR["Argo Rollouts (autoPromotionEnabled: false)"] -.->|"Promoción Manual"| A
```

### 4.2. Instrumentación de Versiones en `Textil-APP`
Para evidenciar visualmente el balanceo de tráfico real entre las réplicas de `Textil-APP` en Kubernetes:
- **`Dockerfile`:** Incorpora `ARG APP_VERSION=v1` y `ENV APP_VERSION=${APP_VERSION}` para construir imágenes diferenciadas (`textil-app:v1`, `textil-app:v2`, `textil-app:v3-error`).
- **Banner Visual de Versión (`Texcore/templates/paginas/base.html`):** Muestra en la cabecera de Textil-APP la imagen activa y el nombre exacto del Pod que respondió (`socket.gethostname()`).
- **Monitor de Tráfico en Vivo (`/rollout-monitor/` y `/api/version/`):** Panel integrado en Textil-APP que consulta continuamente `/api/version/` mostrando los porcentajes exactos de peticiones atendidas por **v1 (azul)**, **v2 (verde)** y **v3-error (rojo con HTTP 500)**, así como la tabla de Pods activos.

### 4.3. Manifiestos YAML Aplicados

#### Rollout Canary (`k8s-rollouts/canary/rollout-canary.yml`)
```yaml
apiVersion: argoproj.io/v1alpha1
kind: Rollout
metadata:
  name: rollout-canary
  labels:
    app: textil-rollout-canary
    strategy: canary
spec:
  replicas: 5
  revisionHistoryLimit: 3
  selector:
    matchLabels:
      app: textil-rollout-canary
  template:
    metadata:
      labels:
        app: textil-rollout-canary
    spec:
      containers:
        - name: textil-app
          image: textil-app:v1
          imagePullPolicy: IfNotPresent
          ports:
            - name: http
              containerPort: 8000
              protocol: TCP
          env:
            - name: DJANGO_SETTINGS_MODULE
              value: "LoginCRUD.settings.production"
            - name: DEBUG
              value: "False"
            - name: ROLLOUT_MODE
              value: "true"
            - name: GUNICORN_WORKERS
              value: "1"
            - name: GUNICORN_KEEP_ALIVE
              value: "0"
  strategy:
    canary:
      steps:
        - setWeight: 20
        - pause: {}
        - setWeight: 40
        - pause:
            duration: 60s
        - setWeight: 60
        - pause: {}
        - setWeight: 80
        - pause:
            duration: 60s
```

#### Rollout Blue-Green (`k8s-rollouts/blue-green/rollout-bluegreen.yml`)
```yaml
apiVersion: argoproj.io/v1alpha1
kind: Rollout
metadata:
  name: rollout-bluegreen
  labels:
    app: textil-rollout-bluegreen
    strategy: bluegreen
spec:
  replicas: 2
  revisionHistoryLimit: 3
  selector:
    matchLabels:
      app: textil-rollout-bluegreen
  template:
    metadata:
      labels:
        app: textil-rollout-bluegreen
    spec:
      containers:
        - name: textil-app
          image: textil-app:v1
          imagePullPolicy: IfNotPresent
          ports:
            - name: http
              containerPort: 8000
              protocol: TCP
          env:
            - name: DJANGO_SETTINGS_MODULE
              value: "LoginCRUD.settings.production"
            - name: DEBUG
              value: "False"
            - name: ROLLOUT_MODE
              value: "true"
            - name: GUNICORN_WORKERS
              value: "1"
            - name: GUNICORN_KEEP_ALIVE
              value: "0"
  strategy:
    blueGreen:
      activeService: rollout-bluegreen-active
      previewService: rollout-bluegreen-preview
      autoPromotionEnabled: false
      scaleDownDelaySeconds: 30
```

---

## 5. Desarrollo Paso a Paso y Evidencias de Ejecución

### Fase 1: Preparación del Entorno, Imágenes Diferenciadas y Argo Rollouts

#### Paso 1: Construir las 3 imágenes diferenciadas de Textil-APP y cargarlas en Minikube
Desde PowerShell en `D:\Proyectos\Textil-APP`, construye y carga las imágenes `v1`, `v2` y `v3-error`:

```powershell
cd D:\Proyectos\Textil-APP

docker build --build-arg APP_VERSION=v1 -t textil-app:v1 .
docker build --build-arg APP_VERSION=v2 -t textil-app:v2 .
docker build --build-arg APP_VERSION=v3-error -t textil-app:v3-error .

minikube image load textil-app:v1
minikube image load textil-app:v2
minikube image load textil-app:v3-error

minikube image ls | Select-String "textil-app"
```

> 📸 **Evidencia #1 (Captura de Pantalla):** Consola mostrando las tres imágenes diferenciadas (`textil-app:v1`, `textil-app:v2`, `textil-app:v3-error`) cargadas dentro de Minikube.

#### Paso 2: Instalar Argo Rollouts (`--server-side`) y abrir el Dashboard Web
Si aún no lo ejecutaste con `--server-side`, instala los CRDs y el controlador de Argo Rollouts, verifica el plugin y abre el Dashboard en `http://localhost:3100`:

```powershell
kubectl create namespace argo-rollouts
kubectl apply --server-side --force-conflicts -n argo-rollouts -f https://github.com/argoproj/argo-rollouts/releases/latest/download/install.yaml
kubectl rollout restart deployment/argo-rollouts -n argo-rollouts
kubectl wait --for=condition=Ready pods --all -n argo-rollouts --timeout=120s
kubectl get pods -n argo-rollouts
```

En una ventana dedicada de PowerShell, inicia el Dashboard gráfico:
```powershell
kubectl argo rollouts dashboard
```
Abre **`http://localhost:3100`** en tu navegador.

> 📸 **Evidencia #2 (Captura de Pantalla):** Controlador `argo-rollouts` en estado `Running (1/1)` y Dashboard web en `http://localhost:3100`.

---

### Fase 2: Ejecución de la Estrategia Canary sobre Textil-APP (Incrementos de 20%)

#### Paso 3: Desplegar versión inicial `textil-app:v1` (5 réplicas)
*(Si antes aplicaste el Rollout de prueba anterior, elimínalo primero con `kubectl delete rollout rollout-canary --ignore-not-found` y `kubectl delete svc rollout-canary-service --ignore-not-found`).*

Aplica los manifiestos Canary de **Textil-APP**:

```powershell
kubectl apply -f k8s-rollouts/canary/rollout-canary.yml
kubectl apply -f k8s-rollouts/canary/service-canary.yml
kubectl argo rollouts get rollout rollout-canary --watch
```

Cuando los **5 Pods** de `textil-app:v1` aparezcan en `Running` (`Healthy`), presiona `Ctrl + C` y abre **Textil-APP** con `minikube service`:

```powershell
minikube service rollout-canary-service
```

- **Resultado esperado:** Se abre **Textil-APP** mostrando el banner azul de `textil-app:v1`, el monitor en **100% v1 (Azul)** y los **5 Pods** de `textil-app:v1` respondiendo HTTP `200 OK`.

> 📸 **Evidencia #3 (Captura de Pantalla):** `kubectl argo rollouts get rollout rollout-canary` con 5 Pods de `textil-app:v1` y la pantalla de **Textil-APP** en el navegador con **100% tráfico azul (v1)**.

#### Paso 4: Liberar `textil-app:v2` — Etapa 20% y Pausa Manual
Cambia la imagen del contenedor `textil-app` a la nueva versión **`textil-app:v2`**:

```powershell
kubectl argo rollouts set image rollout-canary textil-app=textil-app:v2
kubectl argo rollouts get rollout rollout-canary
```

- **Resultado esperado:** El Rollout queda en estado **`Paused`** en el paso `1/8` (`setWeight: 20`): **1 Pod en `textil-app:v2`** (20%) y **4 Pods en `textil-app:v1`** (80%).
- En el navegador de **Textil-APP**, haz clic en **"Reiniciar Contadores"** y observa cómo el tráfico se estabiliza en **~20% verde (`textil-app:v2`)** y **~80% azul (`textil-app:v1`)**.

> 📸 **Evidencia #4 (Captura de Pantalla):** Estado `Paused` al **20%** en consola/Dashboard y pantalla de **Textil-APP** evidenciando ~20% de peticiones atendidas por `textil-app:v2` (verde) y ~80% por `textil-app:v1` (azul).

#### Paso 5: Promoción Manual y Validación de Pausas Temporizadas (20% → 40% → 60% → 80% → 100%)
1. **Primera promoción manual (20% → 40% → pausa 60s → 60%):**
   ```powershell
   kubectl argo rollouts promote rollout-canary
   kubectl argo rollouts get rollout rollout-canary --watch
   ```
   - El Rollout escala a **40%** (2 Pods v2 + 3 Pods v1) y ejecuta la **pausa de validación de 60 segundos (`duration: 60s`)**. Haz clic en *"Reiniciar Contadores"* en Textil-APP para capturar el **~40% verde**.
   - Al terminar los 60s, avanza automáticamente a **60%** (3 Pods v2 + 2 Pods v1) y vuelve a quedar **`Paused`** esperando confirmación manual.

> 📸 **Evidencia #5 (Captura de Pantalla):** Avance progresivo en **40% (pausa de 60s)** y **60% (pausa manual)** evidenciado en Argo Rollouts y en el monitor de **Textil-APP**.

2. **Segunda promoción manual (60% → 80% → pausa 60s → 100%):**
   ```powershell
   kubectl argo rollouts promote rollout-canary
   kubectl argo rollouts get rollout rollout-canary --watch
   ```
   - Avanza al **80%** (4 Pods v2 + 1 Pod v1), espera 60 segundos y completa el despliegue al **100%** en **`textil-app:v2`** (5/5 Pods verdes, estado `Healthy`).

> 📸 **Evidencia #6 (Captura de Pantalla):** Despliegue completado al **100%** en **`textil-app:v2`** (5 Pods en `Healthy` y monitor de Textil-APP en **100% verde**).

---

### Fase 3: Simulación de Problema Crítico (`textil-app:v3-error`) y Rollback

#### Paso 6: Liberar versión defectuosa y ejecutar Rollback (`abort` + `undo`)
1. Se simula la liberación de una nueva versión con un error crítico HTTP 500 (**`textil-app:v3-error`**):
   ```powershell
   kubectl argo rollouts set image rollout-canary textil-app=textil-app:v3-error
   kubectl argo rollouts get rollout rollout-canary
   ```
   - Argo Rollouts limita el daño al **20%** (solo 1 Pod defectuoso `textil-app:v3-error` vs 4 Pods sanos `textil-app:v2`) y detiene el avance en **`Paused`**.
   - En el monitor de **Textil-APP** (clic en *"Reiniciar Contadores"*), aparecerán inmediatamente **bloques rojos `500` (~20% errores HTTP 500)** mientras el ~80% sigue respondiendo `200 OK` en verde.

> 📸 **Evidencia #7 (Captura de Pantalla):** Problema simulado detectado en **Textil-APP** (~20% errores **HTTP 500** rojos en `textil-app:v3-error`) y estado `Paused` al 20% en Argo Rollouts.

2. **Ejecutar el Rollback inmediato** para abortar `v3-error` y volver al 100% estable (`textil-app:v2`):
   ```powershell
   kubectl argo rollouts abort rollout-canary
   kubectl argo rollouts undo rollout-canary
   kubectl argo rollouts get rollout rollout-canary
   ```
   - El Pod con error HTTP 500 es eliminado de inmediato y los 5 Pods vuelven al **100% en `textil-app:v2`** (`Healthy`).
   - En el navegador de **Textil-APP**, haz clic en *"Reiniciar Contadores"* y confirma **0% errores HTTP 500** y **100% tráfico verde (`200 OK`)**.

> 📸 **Evidencia #8 (Captura de Pantalla):** Consola ejecutando `abort` + `undo`, Dashboard en `Healthy` y **Textil-APP** restaurada al 100% en `textil-app:v2` sin errores HTTP 500.

---

### Fase 4: Ejecución de la Estrategia Blue-Green sobre Textil-APP

#### Paso 7: Desplegar `textil-app:v1` (Active) y previsualizar `textil-app:v2` (Preview)
Aplica los manifiestos Blue-Green y lanza `textil-app:v2`:

```powershell
kubectl apply -f k8s-rollouts/blue-green/rollout-bluegreen.yml
kubectl apply -f k8s-rollouts/blue-green/service-bluegreen.yml
kubectl argo rollouts get rollout rollout-bluegreen --watch
```

Cuando esté `Healthy` en `textil-app:v1`, presiona `Ctrl + C` y actualiza a `textil-app:v2`:

```powershell
kubectl argo rollouts set image rollout-bluegreen textil-app=textil-app:v2
kubectl argo rollouts get rollout rollout-bluegreen
```

El Rollout entra en estado **`Paused`** (`autoPromotionEnabled: false`). Abre ambos servicios en ventanas separadas:
```powershell
# Terminal A — Servicio Active (Producción: 100% textil-app:v1 Azul)
minikube service rollout-bluegreen-active

# Terminal B — Servicio Preview (Validación QA: 100% textil-app:v2 Verde)
minikube service rollout-bluegreen-preview
```

> 📸 **Evidencia #9 (Captura de Pantalla):** Dos pestañas de **Textil-APP** lado a lado (`active` en **azul v1** y `preview` en **verde v2**) junto al estado `Paused` de `rollout-bluegreen` en Argo Rollouts.

#### Paso 8: Promoción Manual en Blue-Green
Una vez validada `textil-app:v2` en Preview, promueve manualmente a producción:

```powershell
kubectl argo rollouts promote rollout-bluegreen
kubectl argo rollouts get rollout rollout-bluegreen
```

- Recarga (o reinicia contadores en) la pestaña del servicio **`rollout-bluegreen-active`**: verás cómo cambia instantáneamente de **azul (`textil-app:v1`)** a **verde (`textil-app:v2`)** sin tiempo de inactividad.

> 📸 **Evidencia #10 (Captura de Pantalla):** Servicio `rollout-bluegreen-active` sirviendo 100% **`textil-app:v2` (verde)** tras la promoción manual y estado `Healthy` en Argo Rollouts.

---

## 6. Conclusiones

1. **Control Granular con `Rollout` sobre Textil-APP:** Reemplazar el `Deployment` por `argoproj.io/v1alpha1 Rollout` permitió distribuir el tráfico real de **Textil-APP** en incrementos exactos del **20%**, verificado en vivo mediante el monitor de peticiones y los nombres de los Pods.
2. **Validación Segura mediante Pausas y Promoción Manual:** Las pausas temporizadas (`60s`) y las pausas indefinidas (`pause: {}` / `autoPromotionEnabled: false`) permitieron validar manualmente cada etapa antes de promover `textil-app:v2` al 100%.
3. **Contención de Errores HTTP 500 y Rollback Inmediato:** Al simular un fallo real en producción con `textil-app:v3-error` (respuestas HTTP 500), la estrategia Canary contuvo el impacto al 20% y los comandos `abort` + `undo` restauraron el 100% de disponibilidad en `textil-app:v2` en segundos.
4. **Cero Inactividad con Blue-Green:** Separar `activeService` y `previewService` permitió validar `textil-app:v2` en paralelo dentro del mismo clúster antes de conmutar a los usuarios finales de forma instantánea.
