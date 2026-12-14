# Jenkins with the tools the pipeline needs: docker CLI, kubectl, python3, curl.
FROM jenkins/jenkins:lts
USER root
RUN apt-get update && apt-get install -y --no-install-recommends python3 curl && rm -rf /var/lib/apt/lists/*
COPY --from=docker:cli /usr/local/bin/docker /usr/local/bin/docker
COPY --from=registry.k8s.io/kubectl:v1.35.1 /bin/kubectl /usr/local/bin/kubectl
RUN jenkins-plugin-cli --plugins workflow-aggregator git pipeline-stage-view
COPY init.groovy /usr/share/jenkins/ref/init.groovy.d/ete.groovy
USER jenkins
