# ---------------------------------------------------------------------------
# Backups (OCI Object Storage) — bucket + lifecycle + S3-compat credentials
#
# Velero (running in the cluster) writes daily backups here through the OCI
# S3-compatible endpoint. That endpoint does NOT accept instance principals
# or API keys — it requires a Customer Secret Key (an access-key/secret-key
# pair tied to a user), created below. The secret half is only ever returned
# at creation time, so it is surfaced as a sensitive output and must be fed
# into the SOPS-encrypted Velero secret (see k8s/backup/README.md).
#
# Retention is enforced by Velero: a 168h TTL on each backup, after which it
# deletes the backup and garbage-collects its Kopia snapshots. The object
# lifecycle policy is only a backstop, and only for `backups/`: it must never
# touch `kopia/` (see the rule below).
# ---------------------------------------------------------------------------

data "oci_objectstorage_namespace" "ns" {
  compartment_id = var.compartment_id
}

# Object lifecycle policies are enforced by the Object Storage *service
# principal* (objectstorage-<region>), not by the calling user — so that
# principal must itself be authorized to manage objects in the bucket's
# compartment, otherwise PutObjectLifecyclePolicy returns
# 400-InsufficientServicePermissions. The IAM policy below grants exactly
# that. A policy can only grant on its own compartment subtree, so it lives
# at the tenancy root; the statement is then scoped to the resource
# compartment ("in tenancy" when that compartment *is* the root, otherwise
# "in compartment id <ocid>").
locals {
  os_service_principal = "objectstorage-${var.region}"
  backup_policy_scope  = var.compartment_id == var.tenancy_ocid ? "tenancy" : "compartment id ${var.compartment_id}"
}

resource "oci_identity_policy" "objectstorage_lifecycle" {
  compartment_id = var.tenancy_ocid
  name           = "cucco-team-objectstorage-lifecycle"
  description    = "Allow the Object Storage service principal to manage objects so it can enforce bucket lifecycle policies on the Velero backup bucket."

  statements = [
    "Allow service ${local.os_service_principal} to manage object-family in ${local.backup_policy_scope}",
  ]
}

# IAM changes take a short while to propagate to the service principal. Give
# them time before the lifecycle PUT so a fresh apply doesn't race the policy.
resource "time_sleep" "wait_for_os_policy" {
  depends_on      = [oci_identity_policy.objectstorage_lifecycle]
  create_duration = "60s"
}

resource "oci_objectstorage_bucket" "backups" {
  compartment_id = var.compartment_id
  namespace      = data.oci_objectstorage_namespace.ns.namespace
  name           = var.backup_bucket_name
  access_type    = "NoPublicAccess"
  versioning     = "Disabled"
  storage_tier   = "Standard"
}

resource "oci_objectstorage_object_lifecycle_policy" "backups" {
  # Wait for the service-principal IAM grant to exist and propagate.
  depends_on = [time_sleep.wait_for_os_policy]

  bucket    = oci_objectstorage_bucket.backups.name
  namespace = data.oci_objectstorage_namespace.ns.namespace

  # Backstop for the per-backup metadata only. Never widen this to `kopia/`:
  # a Kopia repository is a long-lived store, not a set of dated files. Its
  # format blob (`kopia.repository`) is written once, and unchanged data is
  # referenced by new snapshots from old packs. Deleting by age destroys every
  # repository N days after its creation ("repository not initialized in the
  # provided storage"), which Velero does not repair by itself.
  # The extra week keeps the backstop behind Velero's own TTL: if the metadata
  # vanished first, Velero would never clean up the matching snapshots.
  rules {
    name        = "expire-after-retention"
    target      = "objects"
    action      = "DELETE"
    time_amount = var.backup_retention_days + 7
    time_unit   = "DAYS"
    is_enabled  = true

    object_name_filter {
      inclusion_prefixes = ["backups/"]
    }
  }

  # Clean up incomplete multipart uploads (Kopia/restic can leave these behind
  # on interrupted runs) so they don't accumulate untracked storage.
  rules {
    name        = "abort-incomplete-multipart"
    target      = "multipart-uploads"
    action      = "ABORT"
    time_amount = 3
    time_unit   = "DAYS"
    is_enabled  = true
  }
}

# S3-compatible access key for Velero. Tied to the Terraform-runner user; the
# secret_key is shown once, here, and never again.
resource "oci_identity_customer_secret_key" "velero" {
  display_name = "velero-backup-s3"
  user_id      = var.user_ocid
}
