# Every record that exists at Hostinger today (copied from the DNS records page).
# Compare with the Hostinger export before applying: scripts/verify-domain-migration.sh does it by query.
# Names are relative to the domain; "" is the apex. Quotes inside TXT values are part of the record.

locals {
  records = {
    # --- AgentOps (public and admin doors) ---
    agentops_a       = { name = "agentops", type = "A", ttl = 300, rrdatas = ["136.81.215.78"] }
    admin_agentops_a = { name = "admin.agentops", type = "A", ttl = 300, rrdatas = ["136.81.215.78"] }

    # --- Hostinger email ---
    mx = {
      name    = "", type = "MX", ttl = 14400,
      rrdatas = ["5 mx1.hostinger.com.", "10 mx2.hostinger.com."]
    }
    dkim_a       = { name = "hostingermail-a._domainkey", type = "CNAME", ttl = 300, rrdatas = ["hostingermail-a.dkim.mail.hostinger.com."] }
    dkim_b       = { name = "hostingermail-b._domainkey", type = "CNAME", ttl = 300, rrdatas = ["hostingermail-b.dkim.mail.hostinger.com."] }
    dkim_c       = { name = "hostingermail-c._domainkey", type = "CNAME", ttl = 300, rrdatas = ["hostingermail-c.dkim.mail.hostinger.com."] }
    autodiscover = { name = "autodiscover", type = "CNAME", ttl = 300, rrdatas = ["autodiscover.mail.hostinger.com."] }
    autoconfig   = { name = "autoconfig", type = "CNAME", ttl = 300, rrdatas = ["autoconfig.mail.hostinger.com."] }
    dmarc        = { name = "_dmarc", type = "TXT", ttl = 3600, rrdatas = ["\"v=DMARC1; p=none\""] }

    # --- Apex TXT: SPF plus Google verification (all four live in one record set) ---
    apex_txt = {
      name = "", type = "TXT", ttl = 300,
      rrdatas = [
        "\"v=spf1 include:_spf.mail.hostinger.com ~all\"",
        "\"google-gws-recovery-domain-verification=78899980\"",
        "\"google-gws-recovery-domain-verification=78900553\"",
        "\"google-site-verification=431YKKJcJXBGAcWkcq6JDlQsLKGb2JqdERRM0Ju1YNc\"",
      ]
    }

    # --- Google Workspace / domain verification CNAMEs ---
    google_78900553 = { name = "78900553", type = "CNAME", ttl = 3600, rrdatas = ["google.com."] }
    google_78899980 = { name = "78899980", type = "CNAME", ttl = 3600, rrdatas = ["google.com."] }
    google_szomb    = { name = "szombdvrwm32", type = "CNAME", ttl = 14400, rrdatas = ["gv-urt7vnrinxlwwd.dv.googlehosted.com."] }
  }
}
