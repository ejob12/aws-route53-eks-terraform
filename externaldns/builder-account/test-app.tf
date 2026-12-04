resource "kubernetes_namespace" "test" {
  count = var.create_test_resources ? 1 : 0

  metadata {
    name = var.test_namespace
  }
}

resource "kubernetes_deployment" "test" {
  count = var.create_test_resources ? 1 : 0

  metadata {
    name      = "nginx-test"
    namespace = kubernetes_namespace.test[0].metadata[0].name
  }

  spec {
    replicas = 1

    selector {
      match_labels = {
        app = "nginx-test"
      }
    }

    template {
      metadata {
        labels = {
          app = "nginx-test"
        }
      }

      spec {
        container {
          name  = "nginx"
          image = "nginx"

          port {
            container_port = 80
          }
        }
      }
    }
  }
}

resource "kubernetes_service" "test" {
  count = var.create_test_resources ? 1 : 0

  metadata {
    name      = "nginx-test-service"
    namespace = kubernetes_namespace.test[0].metadata[0].name
  }

  spec {
    selector = {
      app = "nginx-test"
    }

    port {
      port        = 80
      target_port = 80
    }

    type = "ClusterIP"
  }

  depends_on = [kubernetes_deployment.test]
}

resource "kubernetes_ingress_v1" "test" {
  count = var.create_test_resources ? 1 : 0

  metadata {
    name      = "nginx-test-ingress"
    namespace = kubernetes_namespace.test[0].metadata[0].name

    annotations = merge(
      {
        "external-dns.kubernetes.io/hostname" = var.test_hostname
      },
      var.test_target == "" ? {} : {
        "external-dns.kubernetes.io/target" = var.test_target
      }
    )
  }

  spec {
    ingress_class_name = var.ingress_class_name

    rule {
      host = var.test_hostname

      http {
        path {
          path      = "/"
          path_type = "Prefix"

          backend {
            service {
              name = kubernetes_service.test[0].metadata[0].name

              port {
                number = 80
              }
            }
          }
        }
      }
    }
  }

  depends_on = [helm_release.external_dns]
}
