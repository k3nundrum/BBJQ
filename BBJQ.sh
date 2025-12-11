#!/usr/bin/env bash
set -euo pipefail

shopt -s nullglob

USERS=( *_users.json )
COMPS=( *_computers.json )

if ! command -v jq >/dev/null 2>&1; then
  echo "[-] jq not found. Install jq and retry." >&2
  exit 1
fi

out() { printf "%b\n" "$*"; }
hr()  { out "────────────────────────────────────────────────────────"; }

mkdir -p bh_out

# ---------- COMPUTERS ----------
if ((${#COMPS[@]})); then
  out "[+] Processing computers: ${COMPS[*]}"
  jq -r '.data[].Properties.name' "${COMPS[@]}" | sort -u > bh_out/computers_fqdn.txt
  jq -r '.data[].Properties.name | split(".")[0] | sub("\\$";"") + "$"' \
    "${COMPS[@]}" | sort -u > bh_out/computers_netbios_dollar.txt
  jq -r '.data[].Properties
         | "\(.name | split(".")[0] | sub("\\$";"")),\(.operatingsystem // "Unknown")"' \
    "${COMPS[@]}" | sort -u > bh_out/computers_os.csv
  jq -r '.data[].Properties
         | select((.description//"") | test("Domain Controller";"i"))
         | .name' "${COMPS[@]}" | sort -u > bh_out/dcs.txt
  jq -r '.data[].Properties | select(.unconstraineddelegation==true) | .name' \
    "${COMPS[@]}" | sort -u > bh_out/unconstrained_delegation.txt
  jq -r '.data[].Properties | select(.trustedtoauth==true) | .name' \
    "${COMPS[@]}" | sort -u > bh_out/rbcd_computers.txt
  jq -r '.data[].Properties | select(.haslaps==true) | .name' \
    "${COMPS[@]}" | sort -u > bh_out/laps_present.txt

  # Computers with SPNs that are in DA
  jq -r '.data[].Properties
         | select(
             ((.serviceprincipalnames // []) | length) > 0
             and ((.memberof // []) | join(" ") | test("CN=Domain Admins,"; "i"))
           )
         | .name' \
    "${COMPS[@]}" | sort -u > bh_out/computers_spn_da.txt

  # Computers with SPNs that are in EA
  jq -r '.data[].Properties
         | select(
             ((.serviceprincipalnames // []) | length) > 0
             and ((.memberof // []) | join(" ") | test("CN=Enterprise Admins,"; "i"))
           )
         | .name' \
    "${COMPS[@]}" | sort -u > bh_out/computers_spn_ea.txt

  # Combined: Computers with SPNs that are DA or EA
  sort -u bh_out/computers_spn_da.txt bh_out/computers_spn_ea.txt \
    > bh_out/computers_spn_da_or_ea.txt
else
  out "[-] No *_computers.json files found."
fi

# ---------- USERS ----------
if ((${#USERS[@]})); then
  out "[+] Processing users: ${USERS[*]}"
  jq -r '.data[].Properties.name' "${USERS[@]}" | sort -u > bh_out/users_upn.txt
  jq -r '.data[].Properties.samaccountname' "${USERS[@]}" | sort -u > bh_out/users_sam.txt
  jq -r '.data[].Properties | select(.enabled==true) | .name' \
    "${USERS[@]}" | sort -u > bh_out/users_enabled.txt
  jq -r '.data[].Properties
         | select(.dontreqpreauth==true and .enabled==true)
         | .samaccountname' "${USERS[@]}" | sort -u > bh_out/users_asrep.txt
  jq -r '.data[].Properties
         | select((.serviceprincipalnames|length) > 0 and .enabled==true)
         | .samaccountname' "${USERS[@]}" | sort -u > bh_out/users_kerberoast.txt
  jq -r '.data[].Properties | select(.admincount==true) | .samaccountname' \
    "${USERS[@]}" | sort -u > bh_out/users_admincount.txt
  jq -r '.data[].Properties | select(.pwdneverexpires==true) | .samaccountname' \
    "${USERS[@]}" | sort -u > bh_out/users_pwdneverexpires.txt
  jq -r '.data[].Properties | select(.passwordnotreqd==true) | .samaccountname' \
    "${USERS[@]}" | sort -u > bh_out/users_pwdnotreqd.txt

  # SPN-bearing enabled users that are Domain Admins
  jq -r '.data[].Properties
         | select(
             .enabled == true
             and ((.serviceprincipalnames // []) | length) > 0
             and ((.memberof // []) | join(" ") | test("CN=Domain Admins,"; "i"))
           )
         | .samaccountname' \
    "${USERS[@]}" | sort -u > bh_out/users_spn_da.txt

  # SPN-bearing enabled users that are Enterprise Admins
  jq -r '.data[].Properties
         | select(
             .enabled == true
             and ((.serviceprincipalnames // []) | length) > 0
             and ((.memberof // []) | join(" ") | test("CN=Enterprise Admins,"; "i"))
           )
         | .samaccountname' \
    "${USERS[@]}" | sort -u > bh_out/users_spn_ea.txt

  # Combined: SPN-bearing enabled users that are DA or EA
  sort -u bh_out/users_spn_da.txt bh_out/users_spn_ea.txt \
    > bh_out/users_spn_da_or_ea.txt
else
  out "[-] No *_users.json files found."
fi

# ---------- TERMINAL HIGHLIGHTS ----------
hr
summary() {
  local label="$1" file="$2" show="${3:-10}"
  if [[ -s "$file" ]]; then
    local count
    count=$(wc -l < "$file" | tr -d ' ')
    out "[*] $label: $count"
    head -n "$show" "$file" | sed 's/^/    /'
  else
    out "[*] $label: 0"
  fi
}

out "[+] Highlights (top 10 shown) - full parse in the /bh_out/ folder:"
summary "Computers (FQDN)"           bh_out/computers_fqdn.txt
summary "Computers (NETBIOS$)"      bh_out/computers_netbios_dollar.txt
summary "Domain Controllers"        bh_out/dcs.txt
summary "Unconstrained Delegation"  bh_out/unconstrained_delegation.txt
summary "RBCD Computers"            bh_out/rbcd_computers.txt
summary "LAPS Present"              bh_out/laps_present.txt
summary "Computers DA/EA with SPNs" bh_out/computers_spn_da_or_ea.txt
summary "Users (UPN)"               bh_out/users_upn.txt
summary "Users (sAM)"               bh_out/users_sam.txt
summary "Enabled Users"             bh_out/users_enabled.txt
summary "AS-REP Roastable"          bh_out/users_asrep.txt
summary "Kerberoastable"            bh_out/users_kerberoast.txt
summary "AdminCount=1"              bh_out/users_admincount.txt
summary "DA/EA with SPNs"           bh_out/users_spn_da_or_ea.txt
summary "Pwd Never Expires"         bh_out/users_pwdneverexpires.txt
summary "Password Not Required"     bh_out/users_pwdnotreqd.txt
hr
out "[+] Files written to ./bh_out/. wasn't that easy?"

