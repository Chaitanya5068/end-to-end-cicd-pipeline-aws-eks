FROM eclipse-temurin:21-jre-jammy

WORKDIR /app

RUN groupadd --system appgroup \
    && useradd --system \
       --gid appgroup \
       --no-create-home appuser

COPY --chown=appuser:appgroup \
    target/devops-java-app.jar app.jar

USER appuser

EXPOSE 8080

ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75.0"

ENTRYPOINT ["java", "-jar", "app.jar"]
