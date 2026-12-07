# Despliegue Progresivo de Textil-APP con Argo Rollouts (Canary & Blue-Green)

Esta carpeta contiene los manifiestos de **Kubernetes + Argo Rollouts** (`argoproj.io/v1alpha1`, `kind: Rollout`) para desplegar **Textil-APP** con entregas progresivas, promoción manual, pausas de validación y rollback controlado.

## Estructura

- `canary/`
  - `rollout-canary.yml`: Recurso `Rollout` con 5 réplicas de **Textil-APP** e incrementos progresivos de **20% -> 40% -> 60% -> 80% -> 100%**, pausas indefinidas para promoción manual (`pause: {}`) y pausas temporizadas (`duration: 60s`).
  - `service-canary.yml`: Servicio `NodePort` (`8000:30100/TCP`) que balancea el tráfico en tiempo real entre los Pods v1 y v2 de `Textil-APP`.
- `blue-green/`
  - `rollout-bluegreen.yml`: Recurso `Rollout` de **Textil-APP** con estrategia **Blue-Green**, `autoPromotionEnabled: false` (promoción manual obligatoria), `activeService` y `previewService`.
  - `service-bluegreen.yml`: Dos servicios `NodePort` independientes: `rollout-bluegreen-active` (`:30200`) y `rollout-bluegreen-preview` (`:30201`).

## Imágenes Diferenciadas de Textil-APP

| Versión | Imagen Docker | Banner y Comportamiento en Textil-APP |
| :--- | :--- | :--- |
| **v1 (Estable inicial)** | `textil-app:v1` | Banner **Azul** — HTTP `200 OK` (Versión Estable). |
| **v2 (Nueva versión)** | `textil-app:v2` | Banner **Verde** — HTTP `200 OK` (Nueva Versión v2). |
| **v3-error (Fallo simulado)** | `textil-app:v3-error` | Banner **Rojo** — Endpoint `/api/version/` retorna **HTTP `500 ERROR`** para simular un incidente y ejecutar Rollback. |

## Informe Completo y Guía de Comandos

Consulta [`docs/INFORME_ARGO_ROLLOUTS.md`](../docs/INFORME_ARGO_ROLLOUTS.md) para ver el paso a paso de construcción de imágenes diferenciadas, instalación de Argo Rollouts (`--server-side`), dashboard web y capturas de evidencia.
