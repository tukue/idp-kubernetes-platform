package kubernetes.security

workload_kinds := {"Deployment", "StatefulSet", "DaemonSet"}

is_workload if {
  input.kind in workload_kinds
}

pod_spec := input.spec.template.spec if {
  is_workload
}

deny contains msg if {
  is_workload
  not pod_spec.securityContext.runAsNonRoot
  msg := sprintf("%s %s must set pod securityContext.runAsNonRoot to true", [input.kind, input.metadata.name])
}

deny contains msg if {
  is_workload
  container := pod_spec.containers[_]
  container.securityContext.privileged == true
  msg := sprintf("%s %s container %s must not be privileged", [input.kind, input.metadata.name, container.name])
}

deny contains msg if {
  is_workload
  container := pod_spec.containers[_]
  container.securityContext.allowPrivilegeEscalation != false
  msg := sprintf("%s %s container %s must disable privilege escalation", [input.kind, input.metadata.name, container.name])
}

deny contains msg if {
  is_workload
  container := pod_spec.containers[_]
  container.securityContext.readOnlyRootFilesystem != true
  msg := sprintf("%s %s container %s must use a read-only root filesystem", [input.kind, input.metadata.name, container.name])
}

deny contains msg if {
  is_workload
  container := pod_spec.containers[_]
  not container.resources.requests.cpu
  msg := sprintf("%s %s container %s must set a CPU request", [input.kind, input.metadata.name, container.name])
}

deny contains msg if {
  is_workload
  container := pod_spec.containers[_]
  not container.resources.requests.memory
  msg := sprintf("%s %s container %s must set a memory request", [input.kind, input.metadata.name, container.name])
}

deny contains msg if {
  is_workload
  container := pod_spec.containers[_]
  not container.resources.limits.cpu
  msg := sprintf("%s %s container %s must set a CPU limit", [input.kind, input.metadata.name, container.name])
}

deny contains msg if {
  is_workload
  container := pod_spec.containers[_]
  not container.resources.limits.memory
  msg := sprintf("%s %s container %s must set a memory limit", [input.kind, input.metadata.name, container.name])
}

deny contains msg if {
  is_workload
  container := pod_spec.containers[_]
  endswith(container.image, ":latest")
  msg := sprintf("%s %s container %s must not use the latest image tag", [input.kind, input.metadata.name, container.name])
}

# Images with no tag (e.g. "nginx", "registry:5000/api") implicitly resolve to :latest.
# Digest references (repo@sha256:...) are immutable and allowed.
deny contains msg if {
  is_workload
  container := pod_spec.containers[_]
  not image_has_tag(container.image)
  msg := sprintf("%s %s container %s must use an explicit image tag or digest (implicit latest is denied)", [input.kind, input.metadata.name, container.name])
}

image_has_tag(image) if {
  contains(image, "@")
}

image_has_tag(image) if {
  parts := split(image, "/")
  last := parts[count(parts) - 1]
  contains(last, ":")
}

deny contains msg if {
  is_workload
  container := pod_spec.containers[_]
  not container.readinessProbe
  msg := sprintf("%s %s container %s must define a readiness probe", [input.kind, input.metadata.name, container.name])
}

deny contains msg if {
  is_workload
  container := pod_spec.containers[_]
  not container.livenessProbe
  msg := sprintf("%s %s container %s must define a liveness probe", [input.kind, input.metadata.name, container.name])
}

deny contains msg if {
  is_workload
  container := pod_spec.containers[_]
  not container.startupProbe
  msg := sprintf("%s %s container %s must define a startup probe", [input.kind, input.metadata.name, container.name])
}

deny contains msg if {
  is_workload
  not input.metadata.labels["platform.example.com/owner"]
  msg := sprintf("%s %s must declare a platform owner label", [input.kind, input.metadata.name])
}

deny contains msg if {
  is_workload
  not input.metadata.labels["platform.example.com/environment"]
  msg := sprintf("%s %s must declare a platform environment label", [input.kind, input.metadata.name])
}
