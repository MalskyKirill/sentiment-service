# Sentiment Service

В рамках итогового проекта по оркестрации и контейнеризации я написал небольшой REST-сервис на Java, развернул его в Kubernetes и проверил балансировку, автоматическое масштабирование и мониторинг.

Анализ тональности пока работает по словарю положительных и отрицательных слов — это предусмотренный заданием упрощённый вариант. Обученную модель, GPU, serverless и RL в приложении не использовал.

## Стек

Java 21 · Spring Boot 4.2.0 · Maven Wrapper · Actuator / Micrometer · Docker / jlink · Kubernetes · Cilium · Metrics Server · Helm · Prometheus · Grafana.

Публичный образ: [malskykirill/sentiment-service:2.1](https://hub.docker.com/r/malskykirill/sentiment-service). Архитектура `linux/amd64`, локальный размер около 100 МБ (ограничение задания — 150 МБ).

## API

```bash
curl 'http://localhost:8080/api/sentiment?text=hello'
# {"sentiment":"positive"}
curl 'http://localhost:8080/api/sentiment?text=bad'
# {"sentiment":"negative"}
curl 'http://localhost:8080/api/sentiment?text=table'
# {"sentiment":"neutral"}
curl 'http://localhost:8080/actuator/health'
curl 'http://localhost:8080/actuator/prometheus'
```

## Локальный запуск

Требуется JDK 21.

```bash
./mvnw clean package
./mvnw spring-boot:run
```

Альтернативно — Docker:

```bash
./mvnw clean package
docker buildx build --platform linux/amd64 --load -t sentiment-service:2.1 .
docker run --rm -p 8080:8080 sentiment-service:2.1
```

На Apple Silicon запуск amd64 использует эмуляцию; время запуска может отличаться от x86-64. Для Docker Hub-образа вместо сборки можно выполнить `docker run --rm -p 8080:8080 malskykirill/sentiment-service:2.1`.

## Структура репозитория

```text
src/                              # REST API, классификатор, тесты
Dockerfile                        # multi-stage, jlink runtime
pom.xml
scripts/setup-cluster.sh          # Metrics Server, Cilium Ingress, Node IPAM
k8s/deployment.yaml               # 3 реплики, probes, requests/limits
k8s/service.yaml                  # LoadBalancer :8080
k8s/ingress.yaml                  # /api, Cilium
k8s/hpa.yaml                      # CPU 50%, 3–4 реплики
monitoring/values.yaml            # kube-prometheus-stack
monitoring/service-monitor.yaml   # /actuator/prometheus
monitoring/sentiment-dashboard.json
```

## Развёртывание в KillerCoda

Я проверил развёртывание на [Kubernetes Playground](https://killercoda.com/playgrounds/scenario/kubernetes), 2 узла, Kubernetes v1.37.1, Cilium 1.20.3. Скрипт рассчитан на эту среду; не запускайте без проверки в production. Опция `--kubelet-insecure-tls` используется только для учебной среды. В Minikube потребуются соответствующие его окружению настройка Ingress и LoadBalancer.

```bash
git clone https://github.com/MalskyKirill/sentiment-service.git
cd sentiment-service
bash scripts/setup-cluster.sh
kubectl apply -f k8s/
kubectl rollout status deployment/sentiment-service --timeout=240s
kubectl get deployment,pods,svc,ingress,hpa -o wide
kubectl top nodes
kubectl top pods
```

После назначения адресов LoadBalancer:

```bash
SERVICE_IP=$(kubectl get svc sentiment-service -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
INGRESS_IP=$(kubectl -n kube-system get svc cilium-ingress -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
curl -fsS "http://${SERVICE_IP}:8080/api/sentiment?text=hello"
curl -fsS "http://${INGRESS_IP}/api/sentiment?text=bad"
```

Если IP отсутствует, проверьте `kubectl get svc` и `kubectl -n kube-system get svc cilium-ingress`; дождитесь назначения адреса перед вызовом API. IP является адресом узла лаборатории, а не гарантированно публичным адресом в интернете.

## Балансировка и HPA

```bash
for i in $(seq 1 100); do
  curl -fsS "http://${SERVICE_IP}:8080/api/sentiment?text=hello" >/dev/null || break
done
for pod in $(kubectl get pods -l app=sentiment-service -o jsonpath='{.items[*].metadata.name}'); do
  echo "=== $pod ==="
  kubectl get --raw "/api/v1/namespaces/default/pods/${pod}:8080/proxy/actuator/prometheus" \
    | grep '^http_server_requests_seconds_count{' | grep 'uri="/api/sentiment"'
done
```

Счётчики накопительные: для точного распределения отдельной серии снимите значения до и после нагрузки.

Нагрузочный Pod (не более 300 секунд):

```bash
kubectl apply -f - <<'YAML'
apiVersion: v1
kind: Pod
metadata:
  name: sentiment-load
spec:
  restartPolicy: Never
  activeDeadlineSeconds: 300
  containers:
    - name: load-generator
      image: busybox:1.36
      resources:
        requests:
          cpu: 20m
          memory: 16Mi
        limits:
          cpu: 300m
          memory: 64Mi
      command:
        - sh
        - -c
        - |
          for i in 1 2 3 4 5 6 7 8; do
            (while true; do wget -q -O /dev/null 'http://sentiment-service:8080/api/sentiment?text=hello'; done) &
          done
          wait
YAML
```

В отдельном терминале:

```bash
kubectl get hpa sentiment-hpa -w
# после проверки остановить watch: Ctrl+C
kubectl describe hpa sentiment-hpa
kubectl delete pod sentiment-load --ignore-not-found
```

Обратное масштабирование может занять около пяти минут из-за стандартного окна стабилизации HPA. Нагрузочный тест HPA проводился до установки мониторинга; не повторяйте интенсивную нагрузку без проверки ресурсов стенда.

## Мониторинг

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm upgrade --install prometheus prometheus-community/kube-prometheus-stack \
  --version 94.2.0 --namespace monitoring --create-namespace \
  -f monitoring/values.yaml --timeout 10m
kubectl apply -f monitoring/service-monitor.yaml
kubectl get pods -n monitoring
kubectl top pods -n monitoring --containers
```

На чистом стенде Grafana запускается с исправленной конфигурацией. При обновлении старого Deployment с RollingUpdate на Recreate, если Helm сообщает о конфликте `rollingUpdate`, выполните `kubectl patch deployment prometheus-grafana -n monitoring --type=merge -p '{"spec":{"strategy":{"type":"Recreate","rollingUpdate":null}}}'` и повторите Helm upgrade. Grafana в учебном стенде использует временное хранилище; экспортируйте нужные настройки перед заменой Pod.

В отдельных терминалах:

```bash
kubectl -n monitoring port-forward svc/prometheus-kube-prometheus-prometheus 9090:9090
kubectl -n monitoring port-forward svc/prometheus-grafana 3000:80
```

Для KillerCoda добавьте `--address=0.0.0.0` к обеим командам и используйте меню Traffic / Ports (9090 и 3000). Открывайте доступ только на время лаборатории. Для локального кластера используйте `http://localhost:9090/targets` и `http://localhost:3000`.

Пароль пользователя `admin` Grafana:

```bash
kubectl -n monitoring get secret prometheus-grafana -o jsonpath='{.data.admin-password}' | base64 -d; echo
```

Не публикуйте пароль. В Grafana: Dashboards → New → Import, загрузите `monitoring/sentiment-dashboard.json`, выберите Prometheus при необходимости. Включите обновление каждые 10–15 с, диапазон Last 15 minutes. Проверьте запрос:

```promql
up{namespace="default",service="sentiment-service"}
```

Для демонстрации графиков HTTP:

```bash
for i in $(seq 1 600); do
  curl -fsS --max-time 3 "http://${SERVICE_IP}:8080/api/sentiment?text=hello" >/dev/null || break
  sleep 0.2
done
```

При отсутствии новых HTTP-запросов скорость равна нулю, средняя задержка не определена (`NaN`): это не означает сбой сбора метрик.

## Результаты лабораторных экспериментов

| Показатель | Результат |
|---|---|
| Docker-образ | ≈100 МБ против ≈239 МБ исходного |
| Deployment | 3/3 Ready |
| API | HTTP 200 через Service и Ingress |
| Балансировка | 35 / 34 / 33, включая 2 предварительных запроса |
| HPA | 3 → 4 → 3, максимальный наблюдаемый CPU 193% от request |
| Prometheus | 3/3 targets UP |
| Grafana | 6 панелей; ≈4,7 req/s, средняя серверная задержка ≈1–1,9 мс, heap ≈16–25 МиБ |

Значения Grafana я приблизительно определил по графикам умеренной нагрузки. Это не измерение предельной производительности, P95 или качества ML-модели.

## Научные источники

- [Cloud Native System for LLM Inference Serving (2025)](https://arxiv.org/abs/2507.18007)
- [KIS-S (2025)](https://arxiv.org/abs/2507.07932)
- [HAS-GPU (2025)](https://arxiv.org/abs/2505.01968)
- [ServerlessLLM (2024)](https://arxiv.org/abs/2401.14351)
- [Enhancing Kubernetes Automated Scheduling (2024)](https://arxiv.org/abs/2403.07905)
