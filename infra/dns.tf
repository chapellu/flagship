# ---------------------------------------------------------------------------
# DNS (OCI DNS) — full management of the chapellu.fr zone
#
# For a brand-new domain, Terraform creates the zone on first apply. If the
# zone was already created in the OCI console (to grab the OCI nameservers and
# set them at the OVH registrar before applying), import it into state first
# instead — see the README / terraform-import workflow. Either way, from then
# on Terraform is the source of truth for the zone.
#
# System records (SOA, apex NS delegation, DNSKEY) are generated and managed
# by OCI itself and are intentionally NOT declared as rrsets here — they are
# left untouched. DNSSEC is enabled on the zone, so we pin dnssec_state to
# ENABLED to keep Terraform from trying to unsign it.
# ---------------------------------------------------------------------------

locals {
  dns_compartment_id = var.dns_compartment_id != "" ? var.dns_compartment_id : var.compartment_id
}

resource "oci_dns_zone" "chapellu" {
  compartment_id = local.dns_compartment_id
  name           = var.dns_zone_name
  zone_type      = "PRIMARY"
  scope          = "GLOBAL"
  dnssec_state   = "ENABLED"
}

# A record for Grafana, pointing at the VM's public IP. This replaces the
# previously-manual console step.
resource "oci_dns_rrset" "blog_a" {
  zone_name_or_id = oci_dns_zone.chapellu.id
  domain          = "blog.${var.dns_zone_name}"
  rtype           = "A"
  compartment_id  = local.dns_compartment_id

  items {
    domain = "blog.${var.dns_zone_name}"
    rtype  = "A"
    ttl    = 300
    rdata  = oci_core_instance.main.public_ip
  }
}

# A record for the throwaway UI prototype (apps/proto-shell). Deliberately a
# separate rrset rather than a CNAME onto blog: the prototype is meant to be
# deleted, and a distinct resource is a clean single-line removal.
resource "oci_dns_rrset" "proto_a" {
  zone_name_or_id = oci_dns_zone.chapellu.id
  domain          = "proto.${var.dns_zone_name}"
  rtype           = "A"
  compartment_id  = local.dns_compartment_id

  items {
    domain = "proto.${var.dns_zone_name}"
    rtype  = "A"
    ttl    = 300
    rdata  = oci_core_instance.main.public_ip
  }
}

# A record for the app (chapellu/intendance, its own repository). Like the
# prototype's, a separate rrset rather than a CNAME: the prototype's record is
# meant to be deleted one day, and neither should depend on the other.
resource "oci_dns_rrset" "intendance_a" {
  zone_name_or_id = oci_dns_zone.chapellu.id
  domain          = "intendance.${var.dns_zone_name}"
  rtype           = "A"
  compartment_id  = local.dns_compartment_id

  items {
    domain = "intendance.${var.dns_zone_name}"
    rtype  = "A"
    ttl    = 300
    rdata  = oci_core_instance.main.public_ip
  }
}

# A record for the land-search tool (apps/terrain, k8s/terrain). Separate
# rrset like the others: DNS-only change, no effect on the instance.
resource "oci_dns_rrset" "terrain_a" {
  zone_name_or_id = oci_dns_zone.chapellu.id
  domain          = "terrain.${var.dns_zone_name}"
  rtype           = "A"
  compartment_id  = local.dns_compartment_id

  items {
    domain = "terrain.${var.dns_zone_name}"
    rtype  = "A"
    ttl    = 300
    rdata  = oci_core_instance.main.public_ip
  }
}

# A record for the private site (its own private repository, k8s/flux/aventures.yaml).
resource "oci_dns_rrset" "aventures_a" {
  zone_name_or_id = oci_dns_zone.chapellu.id
  domain          = "aventures.${var.dns_zone_name}"
  rtype           = "A"
  compartment_id  = local.dns_compartment_id

  items {
    domain = "aventures.${var.dns_zone_name}"
    rtype  = "A"
    ttl    = 300
    rdata  = oci_core_instance.main.public_ip
  }
}

resource "oci_dns_rrset" "grafana_a" {
  zone_name_or_id = oci_dns_zone.chapellu.id
  domain          = "grafana.${var.dns_zone_name}"
  rtype           = "A"
  compartment_id  = local.dns_compartment_id

  items {
    domain = "grafana.${var.dns_zone_name}"
    rtype  = "A"
    ttl    = 300
    rdata  = oci_core_instance.main.public_ip
  }
}

# Réception des alertes e-mail du terrain (k8s/terrain/mailin.yaml) : un
# sous-domaine à part, pour laisser chapellu.fr libre d'avoir un jour une vraie
# messagerie. A pour le défi HTTP-01 du certificat STARTTLS, MX pour le courrier.
resource "oci_dns_rrset" "in_a" {
  zone_name_or_id = oci_dns_zone.chapellu.id
  domain          = "in.${var.dns_zone_name}"
  rtype           = "A"
  compartment_id  = local.dns_compartment_id

  items {
    domain = "in.${var.dns_zone_name}"
    rtype  = "A"
    ttl    = 300
    rdata  = oci_core_instance.main.public_ip
  }
}

resource "oci_dns_rrset" "in_mx" {
  zone_name_or_id = oci_dns_zone.chapellu.id
  domain          = "in.${var.dns_zone_name}"
  rtype           = "MX"
  compartment_id  = local.dns_compartment_id

  items {
    domain = "in.${var.dns_zone_name}"
    rtype  = "MX"
    ttl    = 300
    rdata  = "10 in.${var.dns_zone_name}."
  }
}
