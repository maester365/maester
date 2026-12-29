function Test-MtAdsecGroupNestingLoop {
    <#
    .SYNOPSIS
    Lists groups that are members of themselves through a chain of nested groups.
    #>
    [MaesterTest(
        Id           = 'ADSEC.3024',
        Title        = 'Groups should not be nested in a loop',
        Product      = 'ad',
        Feature      = 'groups',
        Area         = 'privileged-access',
        ResourceType = 'Group',
        Severity     = 'Low',
        UserImpact   = 'Low',
        ImplementationCost = 'Medium',
        Mitre        = ('T1098'),
        Service      = 'ActiveDirectory',
        Platform     = ('Windows'),
        Permission   = ('ActiveDirectory:Ldap:user:ReadProperty'),
        Tag          = ('ADSEC', 'Privileged')
    )]
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $context = Get-AdsecLdapContext
    if ($null -eq $context) { return (Complete-AdsecNotConnected) }

    try {
        $nested = @(Invoke-AdsecLdapSearch -BaseDN $context.DefaultNamingContext -Filter '(&(objectCategory=group)(memberOf=*))' -Attributes 'sAMAccountName', 'memberOf', 'objectSid')
    } catch {
        return (Complete-AdsecInvestigate -Reason "The group memberships could not be read: $($_.Exception.Message)")
    }
    # Edges from each group to the groups it is a member of. Only groups that are themselves members of a
    # group can be in a loop, so the others are not read.
    $names = @{}
    $edges = @{}
    foreach ($group in $nested) {
        $dn = [string]$group.DistinguishedName
        $names[$dn] = if ($group.sAMAccountName) { [string]$group.sAMAccountName } else { Get-AdsecDnLabel $dn }
        $edges[$dn] = @($group.memberOf | ForEach-Object { [string]$_ })
    }
    # Strongly connected components (Tarjan, without recursion): each component of two or more groups, or a
    # group that lists itself, is a loop.
    $index = @{}; $low = @{}; $onStack = @{}; $stack = [System.Collections.Generic.Stack[string]]::new(); $next = 0
    $loops = [System.Collections.Generic.List[object]]::new()
    foreach ($start in @($edges.Keys | Sort-Object)) {
        if ($index.ContainsKey($start)) { continue }
        $work = [System.Collections.Generic.Stack[object]]::new()
        $work.Push(@($start, 0))
        while ($work.Count -gt 0) {
            $frame = $work.Pop()
            $node = $frame[0]; $position = $frame[1]
            if ($position -eq 0) { $index[$node] = $next; $low[$node] = $next; $next++; $stack.Push($node); $onStack[$node] = $true }
            $targets = @($edges[$node] | Where-Object { $edges.ContainsKey($_) })
            $descended = $false
            while ($position -lt $targets.Count) {
                $target = $targets[$position]; $position++
                if (-not $index.ContainsKey($target)) { $work.Push(@($node, $position)); $work.Push(@($target, 0)); $descended = $true; break }
                if ($onStack[$target]) { $low[$node] = [math]::Min($low[$node], $index[$target]) }
            }
            if ($descended) { continue }
            if ($low[$node] -eq $index[$node]) {
                $component = [System.Collections.Generic.List[string]]::new()
                do { $member = $stack.Pop(); $onStack[$member] = $false; $component.Add($member) } while ($member -ne $node)
                if ($component.Count -gt 1 -or $edges[$node] -contains $node) { $loops.Add(@($component | Sort-Object)) }
            }
            if ($work.Count -gt 0) { $parent = $work.Peek()[0]; $low[$parent] = [math]::Min($low[$parent], $low[$node]) }
        }
    }
    $rows = foreach ($loop in $loops) {
        [pscustomobject]@{
            _Ids     = @(@($loop) + @($loop | ForEach-Object { $names[$_] }))
            Groups   = Format-AdsecList -Value @($loop | ForEach-Object { $names[$_] }) -Max 10
            Count    = @($loop).Count
        }
    }
    return (Complete-AdsecCheck -TestId 'ADSEC.3024' -Rows $rows `
        -PassSummary "Well done. None of the $($nested.Count) group(s) nested in other groups is part of a loop." `
        -FailSummary '{0} loop(s) of nested groups: each group in a loop is, through the others, a member of itself.')
}
