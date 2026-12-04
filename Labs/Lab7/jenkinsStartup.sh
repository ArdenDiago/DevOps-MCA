#!/bin/bash

ContainerName="jenkins"
PORTNO=8080

if [[ -n $(docker ps --filter "name=^/${ContainerName}$" --format "{{.Names}}") ]]; then
  echo "Container $ContainerName is already running."

elif [[ -n $(docker ps -a --filter "name=^/${ContainerName}$" --format "{{.Names}}") ]]; then
  docker start "$ContainerName"
  echo -e "Existing Docker Container Started\n\n\tContainer Name: $ContainerName \n\tPortNo: $PORTNO \n"

else
  docker run -d \
    --name "$ContainerName" \
    -p "$PORTNO":8080 \
    -v jenkins_home:/var/jenkins_home \
    jenkins/jenkins:lts
  echo -e "New Docker Container Created and Started\n\n\tContainer Name: $ContainerName \n\tPortNo: $PORTNO \n"
fi

# Install other packages

docker exec -u root -it $ContainerName bash -c "apt-get update && apt-get install -y libatomic1"
