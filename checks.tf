# check blocks run after every plan and apply and emit a warning (without blocking) when an
# invariant is violated.

# Public network access on an endpoint is the visible default (a private endpoint only works once
# an AMPLS fronts the DCE), but it should be a conscious choice: surface every open endpoint.
check "open_endpoints_are_visible" {
  assert {
    condition = alltrue([
      for e in values(var.data_collection_endpoints) : e.secured_by_perimeter || !e.public_network_access_enabled
    ])
    error_message = "At least one data collection endpoint has public network access enabled. That is the workable default until an AMPLS fronts it; scope it into a monitor private link scope and disable public access when the private path exists."
  }
}

# Stream declarations, log files, IIS logs, and Prometheus forwarding all ingest through an
# endpoint: a rule using them without one fails at ingestion time rather than plan time, so
# surface the gap early.
check "rules_needing_an_endpoint_have_one" {
  assert {
    condition = alltrue([
      for r in values(var.data_collection_rules) :
      (
        length(r.stream_declarations) == 0 &&
        (r.data_sources == null ? true : (
          length(r.data_sources.log_files) == 0 &&
          length(r.data_sources.iis_logs) == 0 &&
          length(r.data_sources.prometheus_forwarders) == 0
        ))
      ) || r.data_collection_endpoint != null || r.data_collection_endpoint_id != null
    ])
    error_message = "A rule uses stream declarations, log files, IIS logs, or Prometheus forwarding but has no data collection endpoint; ingestion for those sources goes through a DCE."
  }
}
