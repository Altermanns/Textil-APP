# Despliegue Progresivo con Argo Rollouts (Canary & Blue-Green)

Esta carpeta contiene los manifiestos de **Kubernetes + Argo Rollouts** (`argoproj.io/v1alpha1`, `kind: Rollout`) para ejecutar despliegues progresivos con promoción manual, pausas configuradas y rollback controlado.

## Estructura

- `canary/`
  - `rollout-canary.yml`: Recurso `Rollout` con 5 réplicas e incrementos progresivos de **20% -> 40% -> 60% -> 80% -> 100%**, pausas indefinidas para promoción manual (`pause: {}`) y pausas temporizadas (`duration: 60s`).
  - `service-canary.yml`: Servicio `NodePort` (`80:30100/TCP`) para distribuir el tráfico entre las réplicas v1 y v2.
- `blue-green/`
  - `rollout-bluegreen.yml`: Recurso `Rollout` con estrategia **Blue-Green**, `autoPromotionEnabled: false` (promoción manual obligatoria), `activeService` y `previewService`.
  - `service-bluegreen.yml`: Dos servicios `NodePort` independientes: `rollout-bluegreen-active` (`:30200`) y `rollout-bluegreen-preview` (`:30201`).

## Imágenes Diferenciadas

| Versión | Imagen | Uso en la Demostración |
| :--- | :--- | :--- |
| **v1 (Estable inicial)** | `argoproj/rollouts-demo:blue` | Versión base en producción. |
| **v2 (Nueva versión)** | `argoproj/rollouts-demo:green` | Liberación progresiva Canary (20% en 20%) y validación Preview en Blue-Green. |
| **v3 (Fallo simulado)** | `argoproj/rollouts-demo:red` | Simulación de defecto/incidente para ejecutar `abort` y `undo` (Rollback). |

## Informe Completo y Guía de Comandos

Consulta [`docs/INFORME_ARGO_ROLLOUTS.md`](../docs/INFORME_ARGO_ROLLOUTS.md) para ver el paso a paso de instalación de Argo Rollouts, plugin `kubectl-argo-rollouts`, dashboard web y guía de capturas de pantalla.
