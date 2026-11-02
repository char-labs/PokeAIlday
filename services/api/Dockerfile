FROM eclipse-temurin:25-jdk AS build

WORKDIR /workspace
COPY gradlew gradle.properties settings.gradle.kts build.gradle.kts ./
COPY gradle ./gradle
RUN chmod +x gradlew
RUN ./gradlew --no-daemon dependencies >/dev/null
COPY src ./src
RUN ./gradlew --no-daemon bootJar

FROM eclipse-temurin:25-jdk

RUN addgroup --system pokeailday && adduser --system --ingroup pokeailday pokeailday
WORKDIR /app
COPY --from=build /workspace/build/libs/*.jar /app/app.jar
RUN chown -R pokeailday:pokeailday /app
USER pokeailday
EXPOSE 8080
ENTRYPOINT ["sh", "-c", "exec java ${JAVA_OPTS:-} -Dserver.port=${PORT:-8080} -jar /app/app.jar"]
