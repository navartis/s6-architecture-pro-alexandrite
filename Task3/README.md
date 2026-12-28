# Task3.1: трейсинг с OpenTelemetry и Jaeger

Локальный стенд из двух сервисов на Flask, которые передают трейс в Jaeger через OpenTelemetry SDK. Профиль Minikube изолирован в папке репозитория и не трогает глобальные профили `minikube` и `sprint5`.

## Что лежит в Task3

- `Архитектурное решение по трейсингу.md` - документ с решением.
- `c4-tracing.drawio` и `c4-tracing.png` - схема с новыми красными элементами трейсинга.
- `c4-tracing-alerting.drawio` и `c4-tracing-alerting.png` - вариант с зелеными элементами алертинга.
- `jaeger-trace.png` - скриншот реального трейса из локального стенда.
- `k8s/jaeger-instance.yaml` и `k8s/services.yaml` - манифесты Jaeger и сервисов.
- `services/service-a/` и `services/service-b/` - код, `requirements.txt` и `Dockerfile`.

## Требования

- Docker Desktop.
- Minikube 1.39.0 с драйвером Docker.
- kubectl 1.37.2.
- Доступ в интернет для загрузки образов cert-manager и Jaeger operator.
- Chrome или другой браузер для скриншота Jaeger UI.

Все команды выполняются из корня репозитория. Скрипты `scripts/minikube` и `scripts/kubectl` сами выставляют `MINIKUBE_HOME` и `KUBECONFIG` на папки репозитория.

## Запуск профиля

```bash
scripts/minikube start -p sprint6 --driver=docker --addons=ingress --memory=4096 --cpus=4
scripts/kubectl config use-context sprint6
scripts/kubectl get nodes
```

Ожидается узел `sprint6` в статусе `Ready` и включенный addon `ingress`.

## cert-manager

```bash
scripts/kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.13.3/cert-manager.yaml
scripts/kubectl -n cert-manager wait --for=condition=available deploy --all --timeout=240s
```

## Jaeger operator

```bash
scripts/kubectl create namespace observability --dry-run=client -o yaml | scripts/kubectl apply -f -
scripts/kubectl apply -n observability -f https://github.com/jaegertracing/jaeger-operator/releases/download/v1.51.0/jaeger-operator.yaml
scripts/kubectl -n observability set image deploy/jaeger-operator kube-rbac-proxy=registry.k8s.io/kubebuilder/kube-rbac-proxy:v0.13.1
scripts/kubectl -n observability rollout status deploy/jaeger-operator --timeout=300s
```

Замена образа `kube-rbac-proxy` нужна потому, что указанный в манифесте `gcr.io/kubebuilder/kube-rbac-proxy:v0.13.1` недоступен. Образ `registry.k8s.io/kubebuilder/kube-rbac-proxy:v0.13.1` имеет тот же тег.

## Jaeger

```bash
scripts/kubectl apply -f Task3/k8s/jaeger-instance.yaml
for i in $(seq 1 60); do scripts/kubectl get deploy simplest >/dev/null 2>&1 && break; sleep 2; done
scripts/kubectl rollout status deploy/simplest --timeout=240s
scripts/kubectl get svc simplest-query simplest-collector
scripts/kubectl get svc simplest-collector -o jsonpath='{.spec.ports[*].port}'
```

Ожидаются сервисы `simplest-query` и `simplest-collector`. Среди портов коллектора должны быть 4317 и 4318. Сервисы создаются в default namespace.

## Сборка образов

```bash
scripts/minikube -p sprint6 image build -t service-a:latest Task3/services/service-a
scripts/minikube -p sprint6 image build -t service-b:latest Task3/services/service-b
scripts/minikube -p sprint6 image ls | grep -E 'service-a|service-b'
```

## Развертывание и проверка

```bash
scripts/kubectl apply -f Task3/k8s/services.yaml
scripts/kubectl rollout status deploy/service-a --timeout=120s
scripts/kubectl rollout status deploy/service-b --timeout=120s
scripts/kubectl get pods
```

Вызов цепочки:

```bash
POD=$(scripts/kubectl get pods -l app=service-a -o jsonpath='{.items[0].metadata.name}')
scripts/kubectl exec "$POD" -- wget -qO- http://service-a:8080
sleep 6
```

Ожидаемый ответ: `service-a -> service-b: service-b`. Пауза нужна для отправки спанов через `BatchSpanProcessor`.

## Jaeger UI и скриншот

```bash
scripts/kubectl port-forward svc/simplest-query 16686:16686
```

Откройте `http://localhost:16686`, выберите сервис `service-a` и найдите трейс с двумя сервисами. Ожидается трейс, в котором есть `service-a` и `service-b`, а общее число сервисов равно двум.

В репозитории уже лежит скриншот реального трейса `Task3/jaeger-trace.png`. Если нужно снять новый, получите ID трейса из UI или через API и сохраните результат в отдельный файл, чтобы не перезаписать проверенный скриншот:

```bash
TRACE_ID=$(curl -fsS 'http://localhost:16686/api/traces?service=service-a&limit=20&lookback=1h' | python3 -c '
import json
import sys
data = json.load(sys.stdin)
for item in data.get("data", []):
    names = {process.get("serviceName") for process in item.get("processes", {}).values()}
    if {"service-a", "service-b"} <= names:
        print(item["traceID"])
        break
')
test -n "$TRACE_ID"
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  --headless=new --disable-gpu --hide-scrollbars --no-sandbox \
  --user-data-dir=/tmp/s6-chrome-profile \
  --window-size=1600,1000 --virtual-time-budget=10000 \
  --screenshot="/tmp/jaeger-trace-check.png" \
  "http://localhost:16686/trace/$TRACE_ID"
```

Проверьте новый снимок глазами. Если он лучше, замените `Task3/jaeger-trace.png` только после проверки.

## Остановка и удаление

```bash
scripts/minikube stop -p sprint6
scripts/minikube delete -p sprint6
```

Удалять профиль нужно только после того, как закончили проверку. Состояние профиля, kubeconfig и сертификаты лежат в папках `.minikube/` и `.kube/` и игнорируются git.
