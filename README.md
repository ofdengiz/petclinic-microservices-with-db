# petclinic-microservices-with-db

Jenkins CI/CD for the Spring PetClinic microservices on AWS. Separate nightly,
QA, staging and production pipelines build the services, push images to Amazon
ECR, and deploy a Helm chart versioned with the build number.

## Architecture

![Microservices architecture](docs/microservices-architecture-diagram.jpg)

| Pipeline | What it does |
| --- | --- |
| `jenkinsfile-petclinic-nightly` | Terraform builds a kubeadm cluster on EC2, Ansible bootstraps it, the app is deployed and the Selenium suite runs against it |
| `jenkinsfile-petclinic-weekly-qa` | Builds and tags images in ECR and deploys the chart to the QA cluster on Amazon EKS |
| `jenkinsfile-petclinic-staging` | Builds and tags staging images and deploys the chart to a Rancher-managed cluster |
| `jenkinsfile-petclinic-prod` | Builds and tags production images and deploys the chart to the production namespace |

Prometheus scrapes the Spring Boot Actuator endpoints and Grafana shows
per-service latency, request rates and business metrics.

![Grafana dashboard](docs/grafana-custom-metrics-dashboard.png)

## Stack

Jenkins · Maven · Docker · Amazon ECR · Helm (S3 chart repository) · Kubernetes
(kubeadm, Amazon EKS, Rancher) · Terraform · Ansible · Selenium · Prometheus ·
Grafana

## Design decisions

**One pipeline per environment.** Each pipeline runs the Maven build and unit
tests, builds its own images, and tags them in ECR with the build number, so
environments can be released independently and a running image traces back to
one build.

**Charts are versioned like code.** Each build stamps its number into
`Chart.yaml`, packages the chart and pushes it to an S3-backed Helm repository,
so any release can be reinstalled by version.

**Disposable test clusters.** The nightly pipeline provisions its own kubeadm
cluster with Terraform and Ansible, so functional tests never share state with
a long-lived environment.

## Repository layout

| Path | Contents |
| --- | --- |
| `spring-petclinic-*/` | The Spring Boot services: config, discovery, API gateway, customers, vets, visits, admin |
| `jenkins/` | Pipelines and the build, tag, push and deploy scripts they call |
| `k8s/petclinic_chart/` | Helm chart for the full application |
| `infrastructure/` | Terraform for the Jenkins server, dev server and kubeadm cluster; EKS and Rancher definitions |
| `ansible/` | Cluster bootstrap (`k8s_setup.yaml`), dynamic inventory, Selenium runners |
| `selenium-jobs/` | Headless functional tests |
| `docker/` | Prometheus and Grafana configuration |

## Run locally

```bash
./mvnw clean install -DskipTests
docker compose up
```

The UI is served on port 8080 and Grafana on port 3000.

## Credit

The application is [Spring PetClinic Microservices](https://github.com/spring-petclinic/spring-petclinic-microservices);
this repository adds the delivery pipeline, infrastructure and monitoring around it.
