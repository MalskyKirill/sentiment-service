# ---------- Стадия 1: создание компактной JRE через jlink ----------
FROM eclipse-temurin:21-jdk-alpine AS builder

RUN jlink \
    --add-modules java.base,java.logging,java.naming,java.management,java.management.rmi,java.instrument,java.sql,java.xml,java.desktop,java.net.http,jdk.unsupported,jdk.management,jdk.crypto.ec,jdk.jfr,java.security.jgss \
    --strip-debug \
    --no-header-files \
    --no-man-pages \
    --compress=2 \
    --output /custom-jre

# ---------- Стадия 2: итоговый образ ----------
FROM alpine:3.24

RUN apk add --no-cache libstdc++ zlib ca-certificates tzdata

ENV JAVA_HOME=/opt/java
ENV PATH=$JAVA_HOME/bin:$PATH

COPY --from=builder /custom-jre /opt/java

WORKDIR /app

COPY target/sentiment-service-0.0.1-SNAPSHOT.jar app.jar

EXPOSE 8080

ENTRYPOINT ["java", "-jar", "app.jar"]
