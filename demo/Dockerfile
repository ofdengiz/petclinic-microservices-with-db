FROM public.ecr.aws/docker/library/eclipse-temurin:11-jre
ARG SERVICE
COPY spring-petclinic-${SERVICE}/target/*.jar /app.jar
ENTRYPOINT ["java","-XX:MaxRAMPercentage=60","-Djava.security.egd=file:/dev/./urandom","-jar","/app.jar"]
