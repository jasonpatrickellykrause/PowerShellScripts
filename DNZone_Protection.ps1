# Turns on "Protect object from accidental deletion" for every AD-integrated DNS zone in the
# forest: legacy zones in each domain partition, each domain's DomainDnsZones partition, and
# the forest-wide ForestDnsZones partition.
#
# Usage:
#   .\DNZone_Protection.ps1 -WhatIf     # list the zones that would be changed
#   .\DNZone_Protection.ps1

[CmdletBinding(SupportsShouldProcess = $true)]
param()

Import-Module ActiveDirectory -ErrorAction Stop

$Forest = Get-ADForest

foreach ($Domain in $Forest.Domains) {
    # One DC per domain is enough: the change replicates to the others
    $DC = @((Get-ADDomainController -Discover -DomainName $Domain).HostName)[0]
    $DomainDN = (Get-ADDomain -Identity $Domain -Server $DC).DistinguishedName

    $SearchBases = @($DomainDN, "DC=DomainDnsZones,$DomainDN")
    # ForestDnsZones exists only once, under the forest root domain
    if ($Domain -eq $Forest.RootDomain) { $SearchBases += "DC=ForestDnsZones,$DomainDN" }

    foreach ($SearchBase in $SearchBases) {
        try {
            $Zones = @(Get-ADObject -Server $DC -SearchBase $SearchBase -Filter 'objectClass -eq "dnsZone"' `
                    -Properties ProtectedFromAccidentalDeletion -ErrorAction Stop)
        }
        catch {
            Write-Warning "Could not search $SearchBase on $($DC): $($_.Exception.Message)"
            continue
        }

        foreach ($Zone in $Zones | Where-Object { -not $_.ProtectedFromAccidentalDeletion }) {
            # -Server is required: without it the change goes to a DC of the current
            # domain, which fails for zones that live in another domain
            Set-ADObject -Identity $Zone.DistinguishedName -Server $DC -ProtectedFromAccidentalDeletion $true
            Write-Output "Protected: $($Zone.DistinguishedName)"
        }
    }
}
