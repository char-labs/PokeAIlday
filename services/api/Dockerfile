FROM eclipse-temurin:25-jdk AS build

WORKDIR /workspace
COPY services/api/gradlew services/api/gradle.properties services/api/settings.gradle.kts services/api/build.gradle.kts ./services/api/
COPY services/api/gradle ./services/api/gradle
COPY database ./database
WORKDIR /workspace/services/api
RUN chmod +x gradlew
RUN ./gradlew --no-daemon dependencies >/dev/null
COPY services/api/src ./src
RUN ./gradlew --no-daemon bootJar

FROM eclipse-temurin:25-jdk

RUN addgroup --system pokeailday && adduser --system --ingroup pokeailday pokeailday
WORKDIR /app
COPY --from=build /workspace/services/api/build/libs/*.jar /app/app.jar
RUN chown -R pokeailday:pokeailday /app
USER pokeailday
EXPOSE 8080
ENTRYPOINT ["sh", "-c", "exec java ${JAVA_OPTS:-} -Dserver.port=${PORT:-8080} -jar /app/app.jar"]
