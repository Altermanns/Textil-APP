# Informe Técnico: Despliegue Progresivo con Argo Rollouts en Kubernetes (Estrategias Canary, Blue-Green y Rollback)

---

## Datos Generales

- **Tema:** Implementación de Despliegue Progresivo (*Progressive Delivery*) utilizando Argo Rollouts en Kubernetes (Canary y Blue-Green)
- **Estudiante:** `[TU NOMBRE COMPLETO]`
- **Asignatura:** `[NOMBRE DE LA ASIGNATURA]`
- **Fecha:** `[FECHA DE ENTREGA]`
- **Herramientas Utilizadas:** Docker Desktop, Minikube, Kubernetes (`kubectl`), Argo Rollouts (`argoproj.io/v1alpha1`), plugin `kubectl-argo-rollouts`, GitHub
- **Repositorio Público de Git:** `[INSERTAR_LINK_DE_TU_REPOSITORIO_PUBLICO_AQUI]`
- **Ruta de Manifiestos en el Repositorio:** `k8s-rollouts/` (`k8s-rollouts/canary/` y `k8s-rollouts/blue-green/`)

---

## 1. Introducción

En entornos productivos modernos, actualizar una aplicación reemplazando todos sus contenedores de golpe representa un riesgo alto: si la nueva versión contiene un error lógico, degradación de rendimiento o fallo de configuración, el 100% de los usuarios se ve afectado de inmediato. Aunque el recurso `Deployment` nativo de Kubernetes ofrece actualizaciones `RollingUpdate`, carece de control fino sobre porcentajes exactos de tráfico, pausas controladas para validación humana, promoción manual y entornos paralelos de previsualización.

Para resolver esta limitación surge el enfoque de **Despliegue Progresivo (*Progressive Delivery*)** mediante **Argo Rollouts**, un controlador de Kubernetes que sustituye al recurso `Deployment` por un recurso personalizado llamado **`Rollout`**. Este permite liberar versiones de manera gradual (**Canary**) o mediante entornos paralelos (**Blue-Green**), reduciendo drásticamente el radio de impacto ante fallos y habilitando recuperaciones inmediatas mediante **Rollback**.

---

## 2. Objetivos

### Objetivo General
Implementar, ejecutar y validar un mecanismo de despliegue progresivo en Kubernetes mediante **Argo Rollouts**, aplicando las estrategias **Canary** y **Blue-Green** con imágenes diferenciadas, pausas de validación, promoción manual y recuperación controlada ante fallos (*Rollback*).

### Objetivos Específicos
1. Sustituir el recurso tradicional `Deployment` por el recurso personalizado `Rollout` (`argoproj.io/v1alpha1`).
2. Configurar una estrategia **Canary** con incrementos progresivos del **20%** (`20% → 40% → 60% → 80% → 100%`), incorporando pausas temporizadas (`duration: 60s`) y pausas de **promoción manual** (`pause: {}`).
3. Implementar una estrategia **Blue-Green** con servicios independientes (`activeService` y `previewService`) y promoción manual obligatoria (`autoPromotionEnabled: false`).
4. Utilizar imágenes de contenedor visualmente diferenciadas para **v1 (`blue`)**, **v2 (`green`)** y **v3 con fallo simulado (`red`)**.
5. Simular un incidente en producción durante la etapa Canary y demostrar la ejecución de un **Rollback** (`abort` + `undo`) para restaurar la versión estable sin interrumpir el servicio.

---

## 3. Marco Teórico y Matriz de Cumplimiento

### 3.1. Comparativa: `Deployment` vs `Rollout` y `Canary` vs `Blue-Green`

| Característica | Deployment Nativo (`apps/v1`) | Argo Rollout — Canary | Argo Rollout — Blue-Green |
| :--- | :--- | :--- | :--- |
| **Control de tráfico gradual** | No (reemplazo automático continuo) | Sí, en incrementos exactos (ej. 20% en 20%) | Cambio instantáneo del 100% del tráfico |
| **Pausas entre etapas** | No | Sí, temporizadas (`duration`) e indefinidas (`pause: {}`) | Sí, mediante `autoPromotionEnabled: false` |
| **Entorno de previsualización** | No | Subconjunto de tráfico en producción (20%) | Servicio `preview` dedicado antes de pasar a `active` |
| **Promoción manual** | No | Sí (`kubectl argo rollouts promote`) | Sí (`kubectl argo rollouts promote`) |
| **Rollback controlado** | Básico (`rollout undo`) | Inmediato (`abort` + `undo`) con radio de impacto limitado al 20% | Instantáneo regresando el puntero del servicio `active` |

### 3.2. Verificación de Condiciones Obligatorias

| Condición Obligatoria | Implementación en el Repositorio | Archivo |
| :--- | :--- | :--- |
| Utilizar `Rollout` en lugar de `Deployment` | `apiVersion: argoproj.io/v1alpha1`, `kind: Rollout` | `rollout-canary.yml` y `rollout-bluegreen.yml` |
| Estrategia Canary con incrementos del 20% | `replicas: 5` con pasos `setWeight: 20, 40, 60, 80` (1 Pod = 20%) | `k8s-rollouts/canary/rollout-canary.yml` |
| Pausas entre etapas con duración de validación | `pause: { duration: 60s }` en 40% y 80% | `k8s-rollouts/canary/rollout-canary.yml` |
| Mecanismo de promoción manual | `pause: {}` en 20% y 60% (Canary) + `autoPromotionEnabled: false` (Blue-Green) | Ambos Rollouts |
| Imágenes diferenciadas para v1 y v2 | v1: `argoproj/rollouts-demo:blue`, v2: `:green`, fallo: `:red` | Comandos `set image` |
| Demostración de Rollback ante problema simulado | Despliegue de imagen `:red` (fallo en 20%) + `abort` y `undo` | Paso 6 de este informe |

---

## 4. Diseño y Configuración de los Manifiestos

### 4.1. Arquitectura de Despliegue Progresivo

```mermaid
graph LR
    S["Service: rollout-canary-service (:30100)"] -->|"80% -> 60% -> 40% -> 20%"| V1["Pods v1 (blue)"]
    S -->|"20% -> 40% -> 60% -> 80% -> 100%"| V2["Pods v2 (green)"]
    AR["Argo Rollouts Controller"] -->|"Pausas + Promoción Manual / Rollback"| V1
    AR -->|"Pausas + Promoción Manual / Rollback"| V2
```

```mermaid
graph TD
    A["Active Service (:30200) - Producción"] -->|"v1 Estable (blue)"| RS1["ReplicaSet Blue (v1)"]
    P["Preview Service (:30201) - Validación"] -->|"v2 Nueva (green)"| RS2["ReplicaSet Green (v2)"]
    AR["Argo Rollouts (autoPromotionEnabled: false)"] -.->|"Promoción Manual"| A
```

### 4.2. Manifiestos Canary (`k8s-rollouts/canary/`)
- **`rollout-canary.yml`:** Define el `Rollout` con 5 réplicas iniciando en `argoproj/rollouts-demo:blue` (v1), con incrementos de tráfico del 20% (`20 -> pause: {} -> 40 -> pause: 60s -> 60 -> pause: {} -> 80 -> pause: 60s -> 100`).
- **`service-canary.yml`:** Expone el despliegue mediante un `Service` de tipo `NodePort` en el puerto `30100` apuntando al puerto `8080` de los contenedores.

### 4.3. Manifiestos Blue-Green (`k8s-rollouts/blue-green/`)
- **`rollout-bluegreen.yml`:** Define el `Rollout` con 2 réplicas en v1 (`blue`), configurando `activeService: rollout-bluegreen-active`, `previewService: rollout-bluegreen-preview`, `autoPromotionEnabled: false` y `scaleDownDelaySeconds: 30`.
- **`service-bluegreen.yml`:** Crea los dos servicios `NodePort` independientes: `rollout-bluegreen-active` (`:30200`) para usuarios finales y `rollout-bluegreen-preview` (`:30201`) para pruebas previas a la promoción.

---

## 5. Desarrollo Paso a Paso y Evidencias de Ejecución

### Fase 1: Preparación del Entorno y Controlador Argo Rollouts

#### Paso 1: Inicio de Minikube e instalación de Argo Rollouts
Se inicia el clúster local con Docker Desktop, se crea el namespace `argo-rollouts` y se instala el controlador oficial de Argo Rollouts:

```powershell
minikube start --driver=docker
kubectl create namespace argo-rollouts
kubectl apply -n argo-rollouts -f https://github.com/argoproj/argo-rollouts/releases/latest/download/install.yaml
kubectl wait --for=condition=Ready pods --all -n argo-rollouts --timeout=180s
kubectl get pods -n argo-rollouts
```

> 📸 **Evidencia #1 (Captura de Pantalla):** Terminal mostrando el clúster activo y el pod del controlador `argo-rollouts` en estado `Running (1/1)`.

#### Paso 2: Instalación del plugin `kubectl-argo-rollouts` y apertura del Dashboard Web
Se descarga el plugin CLI de Argo Rollouts para operar promociones, pausas y rollbacks desde `kubectl`, y se inicia su interfaz gráfica en `http://localhost:3100`:

```powershell
New-Item -ItemType Directory -Force -Path "$env:USERPROFILE\bin" | Out-Null
Invoke-WebRequest -Uri "https://github.com/argoproj/argo-rollouts/releases/latest/download/kubectl-argo-rollouts-windows-amd64.exe" -OutFile "$env:USERPROFILE\bin\kubectl-argo-rollouts.exe"
$env:PATH += ";$env:USERPROFILE\bin"

kubectl argo rollouts version
kubectl argo rollouts dashboard
```

> 📸 **Evidencia #2 (Captura de Pantalla):** Salida de `kubectl argo rollouts version` y vista del Dashboard de Argo Rollouts abierto en `http://localhost:3100`.

---

### Fase 2: Ejecución de la Estrategia Canary (Incrementos de 20% + Pausas + Promoción Manual)

#### Paso 3: Despliegue de la versión base v1 (`argoproj/rollouts-demo:blue`)
Se aplican los manifiestos del directorio `k8s-rollouts/canary/` y se expone el servicio con `minikube service` para observar el balanceo real entre los 5 Pods:

```powershell
cd D:\Proyectos\Textil-APP
kubectl apply -f k8s-rollouts/canary/rollout-canary.yml
kubectl apply -f k8s-rollouts/canary/service-canary.yml
kubectl argo rollouts get rollout rollout-canary
minikube service rollout-canary-service
```

- **Resultado esperado:** Estado `Healthy`, 5/5 Pods corriendo la imagen `blue` (v1) y el navegador mostrando el 100% de las respuestas en color **azul**.

> 📸 **Evidencia #3 (Captura de Pantalla):** Salida de `kubectl argo rollouts get rollout rollout-canary` con 5 Pods en v1 (`blue`) y ventana del navegador mostrando 100% tráfico azul.

#### Paso 4: Actualización a v2 (`argoproj/rollouts-demo:green`) — Etapa 20% y Pausa Manual
Se actualiza la imagen del Rollout a la nueva versión `v2` (`green`):

```powershell
kubectl argo rollouts set image rollout-canary rollouts-demo=argoproj/rollouts-demo:green
kubectl argo rollouts get rollout rollout-canary
```

- **Resultado esperado:** El Rollout entra en estado **`Paused`** en el paso `1/8` (`setWeight: 20`), levantando **1 Pod v2 (`green`)** y manteniendo **4 Pods v1 (`blue`)**. El navegador refleja aproximadamente **20% tráfico verde y 80% azul**, esperando validación manual.

> 📸 **Evidencia #4 (Captura de Pantalla):** Consola y Dashboard de Argo Rollouts mostrando el estado `Paused` al **20%** (`ActualWeight: 20`) junto con la cuadrícula del navegador mostrando el ~20% de tráfico verde.

#### Paso 5: Promoción Manual y Validación de Pausas Temporizadas (20% → 40% → 60% → 80% → 100%)
1. Se ejecuta la **primera promoción manual** para avanzar del 20% al 40%:
   ```powershell
   kubectl argo rollouts promote rollout-canary
   kubectl argo rollouts get rollout rollout-canary --watch
   ```
   - El sistema escala a **40%** (2 Pods v2 `green` + 3 Pods v1 `blue`) y se detiene durante la **pausa configurada de 60 segundos (`duration: 60s`)** para validar estabilidad.
   - Al cumplirse los 60 segundos, avanza automáticamente al **60%** (3 Pods v2 `green` + 2 Pods v1 `blue`) y se detiene nuevamente en estado **`Paused`** (`pause: {}`) esperando promoción manual.

> 📸 **Evidencia #5 (Captura de Pantalla):** Evidencia del avance progresivo al **40% (pausa de 60s)** y al **60% (pausa manual)** en la terminal, el Dashboard de Argo Rollouts y el navegador (mayor proporción de cuadros verdes).

2. Se ejecuta la **segunda promoción manual** para avanzar del 60% al 80% y finalizar al 100%:
   ```powershell
   kubectl argo rollouts promote rollout-canary
   kubectl argo rollouts get rollout rollout-canary --watch
   ```
   - El sistema pasa al **80%** (4 Pods v2 + 1 Pod v1), cumple la pausa de validación de **60 segundos** y finalmente completa el despliegue al **100%** en v2 (`green`), quedando los 5 Pods en verde y estado `Healthy`.

> 📸 **Evidencia #6 (Captura de Pantalla):** Estado `Healthy` al **100%** en v2 (`green`), con los 5 Pods en versión verde tanto en Argo Rollouts como en el navegador.

---

### Fase 3: Simulación de Incidente y Ejecución de Rollback

#### Paso 6: Simulación de versión defectuosa (`argoproj/rollouts-demo:red`) y Rollback (`abort` + `undo`)
1. Se simula la liberación de una nueva versión **v3 con un problema crítico (`red`)**:
   ```powershell
   kubectl argo rollouts set image rollout-canary rollouts-demo=argoproj/rollouts-demo:red
   kubectl argo rollouts get rollout rollout-canary
   ```
   - Gracias a la estrategia Canary, el Rollout se detiene en el **20%** (solo 1 Pod `red` vs 4 Pods estables `green`). El navegador evidencia de inmediato la aparición de tráfico **rojo (versión defectuosa)** en una fracción controlada de las peticiones.

> 📸 **Evidencia #7 (Captura de Pantalla):** Detección del problema simulado en etapa Canary 20% (1 Pod `red` en consola/Dashboard y aparición de cuadros rojos en el navegador).

2. Ante el problema detectado, se ejecuta el **aborto y rollback inmediato** hacia la última versión estable (`v2 green`):
   ```powershell
   kubectl argo rollouts abort rollout-canary
   kubectl argo rollouts undo rollout-canary
   kubectl argo rollouts get rollout rollout-canary
   ```
   - El Pod defectuoso (`red`) es terminado de inmediato y el tráfico regresa al **100% a los 5 Pods estables (`green`)**, recuperando el estado `Healthy`.

> 📸 **Evidencia #8 (Captura de Pantalla):** Consola ejecutando `abort` y `undo`, Dashboard de Argo Rollouts de nuevo en `Healthy` (100% `green`) y navegador libre de tráfico rojo.

---

### Fase 4: Ejecución de la Estrategia Blue-Green

#### Paso 7: Despliegue de v1 (`blue`) y publicación de v2 (`green`) en el entorno `Preview`
Se despliegan los manifiestos Blue-Green y se lanza la versión `v2` (`green`):

```powershell
kubectl apply -f k8s-rollouts/blue-green/rollout-bluegreen.yml
kubectl apply -f k8s-rollouts/blue-green/service-bluegreen.yml
kubectl argo rollouts get rollout rollout-bluegreen

kubectl argo rollouts set image rollout-bluegreen rollouts-demo=argoproj/rollouts-demo:green
kubectl argo rollouts get rollout rollout-bluegreen
```

Se abren ambos servicios en paralelo para comparar producción (`active`) contra pruebas (`preview`):
```powershell
# Terminal A: Servicio Active (Producción = 100% Azul v1)
minikube service rollout-bluegreen-active

# Terminal B: Servicio Preview (Validación = 100% Verde v2)
minikube service rollout-bluegreen-preview
```

- **Resultado esperado:** El Rollout queda en estado **`Paused`** (`autoPromotionEnabled: false`). Los usuarios en `active` continúan viendo 100% **azul (v1)** sin interrupción, mientras que el equipo valida 100% **verde (v2)** en `preview`.

> 📸 **Evidencia #9 (Captura de Pantalla):** Estado `Paused` de `rollout-bluegreen` en Argo Rollouts y comparación lado a lado del navegador mostrando `active` en **azul** y `preview` en **verde**.

#### Paso 8: Promoción Manual en Blue-Green y Verificación del Cambio de Tráfico
Una vez validada la versión en `preview`, se promueve manualmente a producción:

```powershell
kubectl argo rollouts promote rollout-bluegreen
kubectl argo rollouts get rollout rollout-bluegreen
```

- **Resultado esperado:** El servicio **`rollout-bluegreen-active`** conmuta instantáneamente de **azul (v1)** a **verde (v2)** sin caída del servicio, y el ReplicaSet anterior (`blue`) se escala a cero después de `scaleDownDelaySeconds: 30`.

> 📸 **Evidencia #10 (Captura de Pantalla):** Servicio `rollout-bluegreen-active` sirviendo 100% **verde (v2)** tras la promoción manual y estado `Healthy` en Argo Rollouts.

---

## 6. Conclusiones

1. **Control Granular con `Rollout`:** Sustituir el `Deployment` estándar por `argoproj.io/v1alpha1 Rollout` permitió gobernar el porcentaje exacto de tráfico en incrementos del **20%**, algo imposible con un `RollingUpdate` convencional.
2. **Validación Segura mediante Pausas y Promoción Manual:** La combinación de pausas con duración definida (`60s`) y pausas indefinidas (`pause: {}` / `autoPromotionEnabled: false`) garantizó la intervención humana para validar cada etapa antes de exponer cambios al 100% de los usuarios.
3. **Mitigación de Fallos y Rollback Instantáneo:** Al simular un incidente liberando la imagen defectuosa (`red`), el impacto quedó contenido en el **20%** inicial del despliegue Canary, y la ejecución de `abort` + `undo` restauró el servicio al 100% en su versión estable (`green`) en segundos.
4. **Complementariedad entre Canary y Blue-Green:** Mientras **Canary** es ideal para validar el comportamiento bajo tráfico real progresivo, **Blue-Green** permite validar completamente la nueva versión en un entorno paralelo (`preview`) y conmutar el tráfico instantáneamente con cero tiempo de inactividad.
