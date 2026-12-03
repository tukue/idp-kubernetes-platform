package kubernetes.security

secure_deployment := {
  "apiVersion": "apps/v1",
  "kind": "Deployment",
  "metadata": {
    "name": "secure-api",
    "labels": {
      "platform.example.com/owner": "platform-team",
      "platform.example.com/environment": "dev"
    }
  },
  "spec": {
    "template": {
      "spec": {
        "securityContext": {"runAsNonRoot": true},
        "containers": [{
          "name": "api",
          "image": "registry.example/api:1.0.0",
          "securityContext": {
            "allowPrivilegeEscalation": false,
            "readOnlyRootFilesystem": true
          },
          "resources": {
            "requests": {"cpu": "100m", "memory": "128Mi"},
            "limits": {"cpu": "500m", "memory": "256Mi"}
          },
          "readinessProbe": {"httpGet": {"path": "/health", "port": 8080}},
          "livenessProbe": {"httpGet": {"path": "/health", "port": 8080}},
          "startupProbe": {"httpGet": {"path": "/health", "port": 8080}}
        }]
      }
    }
  }
}

test_secure_deployment_is_allowed if {
  result := deny with input as secure_deployment
  count(result) == 0
}

test_latest_image_is_denied if {
  insecure := object.union(secure_deployment, {"spec": {"template": {"spec": {"containers": [{"name": "api", "image": "registry.example/api:latest"}]}}}})
  result := deny with input as insecure
  result[_] == "Deployment secure-api container api must not use the latest image tag"
}

test_implicit_latest_image_is_denied if {
  insecure := object.union(secure_deployment, {"spec": {"template": {"spec": {"containers": [{"name": "api", "image": "registry.example/api"}]}}}})
  result := deny with input as insecure
  result[_] == "Deployment secure-api container api must use an explicit image tag or digest (implicit latest is denied)"
}

test_implicit_latest_with_registry_port_is_denied if {
  insecure := object.union(secure_deployment, {"spec": {"template": {"spec": {"containers": [{"name": "api", "image": "registry.example:5000/api"}]}}}})
  result := deny with input as insecure
  result[_] == "Deployment secure-api container api must use an explicit image tag or digest (implicit latest is denied)"
}

test_digest_image_is_allowed if {
  digested := object.union(secure_deployment, {"spec": {"template": {"spec": {"containers": [{"name": "api", "image": "registry.example/api@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}]}}}})
  result := deny with input as digested
  not any_startswith(result, "Deployment secure-api container api must use an explicit image tag")
}

any_startswith(messages, prefix) if {
  startswith(messages[_], prefix)
}
