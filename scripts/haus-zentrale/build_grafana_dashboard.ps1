#requires -Version 7.0
[CmdletBinding()]
param(
    [string]$OutputPath,
    [ValidateSet('Desktop', 'Mobile', 'Draft')]
    [string]$Variant = 'Desktop'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Erzeugt das Grafana-API-Payload-Objekt für das Dashboard „Jaylab Haus-Zentrale“
# aus dem kanonischen Gerätekatalog (scripts/haus-zentrale/devices.json).
# Deutsche Texte und Kommentare in Rechtschreibung von vor 1996.

$devicesPath = Join-Path $PSScriptRoot 'devices.json'
if (-not (Test-Path -LiteralPath $devicesPath)) {
    throw "Kanonische Gerätekonfiguration fehlt: $devicesPath"
}
$devices = Get-Content -Raw -LiteralPath $devicesPath | ConvertFrom-Json

$script:NextPanelId = 1
function Get-NextPanelId {
    $id = $script:NextPanelId
    $script:NextPanelId++
    return $id
}

function New-DatasourceRef {
    return [ordered]@{
        type = 'influxdb'
        uid  = 'f7QzURA7k'
    }
}

function New-FluxTarget {
    param(
        [Parameter(Mandatory)][string]$RefId,
        [Parameter(Mandatory)][string]$Query
    )
    return [ordered]@{
        datasource = New-DatasourceRef
        query      = $Query
        refId      = $RefId
    }
}

function New-ColorOverride {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$HexColor
    )
    return [ordered]@{
        matcher = [ordered]@{
            id      = 'byName'
            options = $Name
        }
        properties = @(
            [ordered]@{
                id    = 'color'
                value = [ordered]@{
                    fixedColor = $HexColor
                    mode       = 'fixed'
                }
            }
        )
    }
}

function New-FieldOverride {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][object[]]$Properties
    )
    return [ordered]@{
        matcher = [ordered]@{
            id      = 'byName'
            options = $Name
        }
        properties = @($Properties)
    }
}

function New-ThresholdSteps {
    param([object[]]$Steps)
    $list = [System.Collections.Generic.List[object]]::new()
    foreach ($s in $Steps) {
        $list.Add([ordered]@{
            color = $s.color
            value = $s.value
        })
    }
    return $list.ToArray()
}

function New-FluxDeviceNameFn {
    param(
        [Parameter(Mandatory)][object[]]$Items,
        [string]$FnName = 'deviceName',
        [string]$IdProp = 'deviceId',
        [string]$NameProp = 'canonicalName',
        [string]$FallbackExpr = 'id'
    )
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("$FnName = (id) =>")
    for ($i = 0; $i -lt $Items.Count; $i++) {
        $item = $Items[$i]
        $prefix = if ($i -eq 0) { '  if' } else { '  else if' }
        $idVal = $item.$IdProp
        $nameVal = $item.$NameProp
        $lines.Add("$prefix id == `"$idVal`" then `"$nameVal`"")
    }
    $lines.Add("  else $FallbackExpr")
    return ($lines -join "`n")
}

function New-FluxDeviceIdOrExpr {
    param([Parameter(Mandatory)][string[]]$DeviceIds)
    $parts = $DeviceIds | ForEach-Object { "    r[`"deviceId`"] == `"$_`"" }
    return ($parts -join " or`n")
}

function New-TimeseriesPanel {
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][hashtable]$GridPos,
        [Parameter(Mandatory)][object[]]$Targets,
        [Parameter(Mandatory)][string]$Unit,
        [string]$Description = '',
        [object[]]$Overrides = @(),
        [object[]]$ThresholdSteps = @(@{ color = 'green'; value = $null }),
        [string]$ThresholdStyleMode = 'off',
        [string]$DrawStyle = 'line',
        [int]$FillOpacity = 0,
        [Nullable[double]]$Min = $null,
        [Nullable[double]]$Max = $null,
        [string]$TimeFrom = '',
        [string[]]$LegendCalcs = @('lastNotNull', 'min', 'max'),
        [string]$LegendDisplayMode = 'table'
    )
    $defaults = [ordered]@{
        color = [ordered]@{
            mode = 'palette-classic'
        }
        custom = [ordered]@{
            axisCenteredZero  = $false
            axisColorMode     = 'text'
            axisLabel         = ''
            axisPlacement     = 'auto'
            barAlignment      = 0
            drawStyle         = $DrawStyle
            fillOpacity       = $FillOpacity
            gradientMode      = 'none'
            hideFrom          = [ordered]@{
                legend  = $false
                tooltip = $false
                viz     = $false
            }
            lineInterpolation = 'linear'
            lineWidth         = 1
            pointSize         = 5
            scaleDistribution = [ordered]@{
                type = 'linear'
            }
            showPoints        = 'auto'
            spanNulls         = $false
            stacking          = [ordered]@{
                group = 'A'
                mode  = 'none'
            }
            thresholdsStyle   = [ordered]@{
                mode = $ThresholdStyleMode
            }
        }
        mappings   = @()
        thresholds = [ordered]@{
            mode  = 'absolute'
            steps = @(New-ThresholdSteps -Steps $ThresholdSteps)
        }
        unit       = $Unit
    }
    if ($null -ne $Min) { $defaults['min'] = $Min }
    if ($null -ne $Max) { $defaults['max'] = $Max }

    $panel = [ordered]@{
        datasource  = New-DatasourceRef
        description = $Description
        fieldConfig = [ordered]@{
            defaults  = $defaults
            overrides = @($Overrides)
        }
        gridPos     = $GridPos
        id          = (Get-NextPanelId)
        options     = [ordered]@{
            legend = [ordered]@{
                calcs       = @($LegendCalcs)
                displayMode = $LegendDisplayMode
                placement   = 'bottom'
                showLegend  = $true
            }
            tooltip = [ordered]@{
                mode = 'single'
                sort = 'none'
            }
        }
        targets     = @($Targets)
        title       = $Title
        type        = 'timeseries'
    }
    if (-not [string]::IsNullOrWhiteSpace($TimeFrom)) {
        $panel['timeFrom'] = $TimeFrom
    }
    return $panel
}

function New-StatPanel {
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][hashtable]$GridPos,
        [Parameter(Mandatory)][object[]]$Targets,
        [string]$Description = '',
        [string]$Unit = 'none',
        [Nullable[int]]$Decimals = $null,
        [string]$ColorMode = 'background',
        [string]$GraphMode = 'none',
        [string]$Orientation = 'auto',
        [string]$TextMode = 'value_and_name',
        [string]$ReduceFields = '',
        [string]$NoValue = '–',
        [object[]]$Mappings = @(),
        [object[]]$ThresholdSteps = @(@{ color = 'green'; value = $null }),
        [object[]]$Overrides = @(),
        [string]$JustifyMode = 'center',
        [Nullable[bool]]$WideLayout = $null,
        [Nullable[int]]$TitleSize = $null,
        [Nullable[int]]$ValueSize = $null
    )
    $defaults = [ordered]@{
        color      = [ordered]@{
            mode = 'thresholds'
        }
        mappings   = @($Mappings)
        noValue    = $NoValue
        thresholds = [ordered]@{
            mode  = 'absolute'
            steps = @(New-ThresholdSteps -Steps $ThresholdSteps)
        }
        unit       = $Unit
    }
    if ($null -ne $Decimals) {
        $defaults['decimals'] = $Decimals
    }
    $textOpts = [ordered]@{}
    if ($null -ne $TitleSize) {
        $textOpts['titleSize'] = [int]$TitleSize
    }
    if ($null -ne $ValueSize) {
        $textOpts['valueSize'] = [int]$ValueSize
    }
    $options = [ordered]@{
        colorMode     = $ColorMode
        graphMode     = $GraphMode
        justifyMode   = $JustifyMode
        orientation   = $Orientation
        reduceOptions = [ordered]@{
            calcs  = @('lastNotNull')
            fields = $ReduceFields
            values = $false
        }
        text          = $textOpts
        textMode      = $TextMode
    }
    if ($null -ne $WideLayout) {
        $options['wideLayout'] = [bool]$WideLayout
    }
    return [ordered]@{
        datasource  = New-DatasourceRef
        description = $Description
        fieldConfig = [ordered]@{
            defaults  = $defaults
            overrides = @($Overrides)
        }
        gridPos     = $GridPos
        id          = (Get-NextPanelId)
        options     = $options
        targets     = @($Targets)
        title       = $Title
        type        = 'stat'
    }
}

function New-TablePanel {
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][hashtable]$GridPos,
        [Parameter(Mandatory)][object[]]$Targets,
        [string]$Description = '',
        [object[]]$Overrides = @(),
        [object[]]$Transformations = @(),
        [string]$NoValue = '–',
        [string]$CellHeight = 'sm',
        [bool]$ShowHeader = $true
    )
    return [ordered]@{
        datasource  = New-DatasourceRef
        description = $Description
        fieldConfig = [ordered]@{
            defaults  = [ordered]@{
                color      = [ordered]@{
                    mode = 'thresholds'
                }
                custom     = [ordered]@{
                    align       = 'auto'
                    cellOptions = [ordered]@{
                        type = 'auto'
                    }
                    inspect     = $false
                }
                mappings   = @()
                noValue    = $NoValue
                thresholds = [ordered]@{
                    mode  = 'absolute'
                    steps = @(New-ThresholdSteps -Steps @(@{ color = 'text'; value = $null }))
                }
            }
            overrides = @($Overrides)
        }
        gridPos         = $GridPos
        id              = (Get-NextPanelId)
        options         = [ordered]@{
            cellHeight = $CellHeight
            footer     = [ordered]@{
                countRows = $false
                fields    = ''
                reducer   = @('sum')
                show      = $false
            }
            showHeader = $ShowHeader
        }
        targets         = @($Targets)
        title           = $Title
        transformations = @($Transformations)
        type            = 'table'
    }
}

function New-RowPanel {
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][int]$Y,
        [Parameter(Mandatory)][bool]$Collapsed,
        [object[]]$ChildPanels = @()
    )
    $rowPanels = if ($Collapsed) { @($ChildPanels) } else { @() }
    return [ordered]@{
        collapsed = $Collapsed
        gridPos   = [ordered]@{
            h = 1
            w = 24
            x = 0
            y = $Y
        }
        id        = (Get-NextPanelId)
        panels    = @($rowPanels)
        title     = $Title
        type      = 'row'
    }
}

function New-ApplianceStatusPanel {
    param(
        [Parameter(Mandatory)]$Plug,
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][hashtable]$GridPos,
        [string]$Description = ''
    )
    $devId = $Plug.deviceId
    $runLabel = $Plug.applianceConfig.runningLabel

    $qState = @"
from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "stateCode" and r["deviceId"] == "$devId")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ _time: r._time, _value: int(v: r._value), _field: "Zustand" }))
  |> group(columns: ["_field"])
"@
    $qPower = @"
from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "powerMeter" and r["_field"] == "power" and r["deviceId"] == "$devId")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value), _field: "Leistung" }))
  |> group(columns: ["_field"])
"@
    $qCycleKwh = @"
from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "cycleEnergyWh" and r["deviceId"] == "$devId")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value) / 1000.0, _field: "Zyklus" }))
  |> group(columns: ["_field"])
"@
    $qCycleMin = @"
from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "cycleDurationMin" and r["deviceId"] == "$devId")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value), _field: "Dauer" }))
  |> group(columns: ["_field"])
"@
    $qFinished = @"
from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "finishedAtEpoch" and r["deviceId"] == "$devId")
  |> filter(fn: (r) => float(v: r._value) > 0.0)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value) * 1000.0, _field: "Letztes Ende" }))
  |> group(columns: ["_field"])
"@

    $stateMappings = @(
        [ordered]@{
            options = [ordered]@{
                '0' = [ordered]@{ color = '#6E7681'; index = 0; text = 'Aus' }
                '1' = [ordered]@{ color = '#3274D9'; index = 1; text = 'Bereit' }
                '2' = [ordered]@{ color = '#FF9830'; index = 2; text = $runLabel }
                '3' = [ordered]@{ color = '#37872D'; index = 3; text = 'Fertig' }
            }
            type    = 'value'
        }
    )
    $stateThresholds = @{
        mode  = 'absolute'
        steps = @(New-ThresholdSteps -Steps @(
            @{ color = '#6E7681'; value = $null },
            @{ color = '#3274D9'; value = 1 },
            @{ color = '#FF9830'; value = 2 },
            @{ color = '#37872D'; value = 3 }
        ))
    }

    $overrides = @(
        (New-FieldOverride -Name 'Zustand' -Properties @(
            [ordered]@{ id = 'mappings'; value = @($stateMappings) },
            [ordered]@{ id = 'thresholds'; value = $stateThresholds }
        )),
        (New-FieldOverride -Name 'Leistung' -Properties @(
            [ordered]@{ id = 'unit'; value = 'watt' },
            [ordered]@{ id = 'decimals'; value = 1 },
            [ordered]@{
                id    = 'thresholds'
                value = [ordered]@{
                    mode  = 'absolute'
                    steps = @(New-ThresholdSteps -Steps @(
                        @{ color = '#37474F'; value = $null },
                        @{ color = '#FF9830'; value = [double]$Plug.applianceConfig.startThresholdW }
                    ))
                }
            }
        )),
        (New-FieldOverride -Name 'Zyklus' -Properties @(
            [ordered]@{ id = 'unit'; value = 'kwatth' },
            [ordered]@{ id = 'decimals'; value = 3 },
            [ordered]@{
                id    = 'thresholds'
                value = [ordered]@{
                    mode  = 'absolute'
                    steps = @(New-ThresholdSteps -Steps @(@{ color = '#37474F'; value = $null }))
                }
            }
        )),
        (New-FieldOverride -Name 'Dauer' -Properties @(
            [ordered]@{ id = 'unit'; value = 'm' },
            [ordered]@{ id = 'decimals'; value = 0 },
            [ordered]@{
                id    = 'thresholds'
                value = [ordered]@{
                    mode  = 'absolute'
                    steps = @(New-ThresholdSteps -Steps @(@{ color = '#37474F'; value = $null }))
                }
            }
        )),
        (New-FieldOverride -Name 'Letztes Ende' -Properties @(
            [ordered]@{ id = 'unit'; value = 'dateTimeFromNow' },
            [ordered]@{
                id    = 'thresholds'
                value = [ordered]@{
                    mode  = 'absolute'
                    steps = @(New-ThresholdSteps -Steps @(@{ color = '#2E4A3E'; value = $null }))
                }
            }
        ))
    )

    return New-StatPanel -Title $Title -Description $Description -GridPos $GridPos `
        -Orientation 'vertical' -JustifyMode 'auto' -WideLayout $true -TitleSize 14 -ValueSize 18 -ReduceFields '/.*/' -Targets @(
            (New-FluxTarget -RefId 'A' -Query $qState),
            (New-FluxTarget -RefId 'B' -Query $qPower),
            (New-FluxTarget -RefId 'C' -Query $qCycleKwh),
            (New-FluxTarget -RefId 'D' -Query $qCycleMin),
            (New-FluxTarget -RefId 'E' -Query $qFinished)
        ) -Overrides $overrides
}

function New-WasherStatusPanels {
    param(
        [Parameter(Mandatory)]$Plug,
        [string]$StatusTitle = 'Waschmaschine — Status',
        [string]$DetailsTitle = 'Waschmaschine — Daten',
        [hashtable]$StatusGridPos = @{ x = 0; y = 1; w = 4; h = 5 },
        [hashtable]$DetailsGridPos = @{ x = 4; y = 1; w = 6; h = 5 },
        [int]$StatusValueSize = 36,
        [string]$StatusDescription = 'Aktueller Zustand (Aus / Bereit / Läuft / Fertig)',
        [string]$DetailsDescription = 'Aktuelle Leistung, Zyklusenergie, Dauer und letztes Programmende'
    )
    $devId = $Plug.deviceId
    $runLabel = $Plug.applianceConfig.runningLabel

    $qState = @"
from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "stateCode" and r["deviceId"] == "$devId")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ _time: r._time, _value: int(v: r._value), _field: "Zustand" }))
  |> group(columns: ["_field"])
"@
    $qPower = @"
from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "powerMeter" and r["_field"] == "power" and r["deviceId"] == "$devId")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value), _field: "Leistung" }))
  |> group(columns: ["_field"])
"@
    $qCycleKwh = @"
from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "cycleEnergyWh" and r["deviceId"] == "$devId")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value) / 1000.0, _field: "Zyklus" }))
  |> group(columns: ["_field"])
"@
    $qCycleMin = @"
from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "cycleDurationMin" and r["deviceId"] == "$devId")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value), _field: "Dauer" }))
  |> group(columns: ["_field"])
"@
    $qFinished = @"
from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "finishedAtEpoch" and r["deviceId"] == "$devId")
  |> filter(fn: (r) => float(v: r._value) > 0.0)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value) * 1000.0, _field: "Letztes Ende" }))
  |> group(columns: ["_field"])
"@

    $stateMappings = @(
        [ordered]@{
            options = [ordered]@{
                '0' = [ordered]@{ color = '#6E7681'; index = 0; text = 'Aus' }
                '1' = [ordered]@{ color = '#3274D9'; index = 1; text = 'Bereit' }
                '2' = [ordered]@{ color = '#FF9830'; index = 2; text = $runLabel }
                '3' = [ordered]@{ color = '#37872D'; index = 3; text = 'Fertig' }
            }
            type    = 'value'
        }
    )
    $stateThresholds = @{
        mode  = 'absolute'
        steps = @(New-ThresholdSteps -Steps @(
            @{ color = '#6E7681'; value = $null },
            @{ color = '#3274D9'; value = 1 },
            @{ color = '#FF9830'; value = 2 },
            @{ color = '#37872D'; value = 3 }
        ))
    }

    $pStatus = New-StatPanel -Title $StatusTitle `
        -Description $StatusDescription `
        -GridPos $StatusGridPos `
        -ColorMode 'background_solid' -TextMode 'value' -JustifyMode 'center' `
        -Orientation 'horizontal' -ValueSize $StatusValueSize -ReduceFields '/.*/' `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qState)) `
        -Overrides @(
            (New-FieldOverride -Name 'Zustand' -Properties @(
                [ordered]@{ id = 'mappings'; value = @($stateMappings) },
                [ordered]@{ id = 'thresholds'; value = $stateThresholds }
            ))
        )

    $detailOverrides = @(
        (New-FieldOverride -Name 'Leistung' -Properties @(
            [ordered]@{ id = 'unit'; value = 'watt' },
            [ordered]@{ id = 'decimals'; value = 1 },
            [ordered]@{
                id    = 'thresholds'
                value = [ordered]@{
                    mode  = 'absolute'
                    steps = @(New-ThresholdSteps -Steps @(
                        @{ color = 'text'; value = $null },
                        @{ color = '#FF9830'; value = [double]$Plug.applianceConfig.startThresholdW }
                    ))
                }
            }
        )),
        (New-FieldOverride -Name 'Zyklus' -Properties @(
            [ordered]@{ id = 'unit'; value = 'kwatth' },
            [ordered]@{ id = 'decimals'; value = 3 },
            [ordered]@{
                id    = 'thresholds'
                value = [ordered]@{
                    mode  = 'absolute'
                    steps = @(New-ThresholdSteps -Steps @(@{ color = 'text'; value = $null }))
                }
            }
        )),
        (New-FieldOverride -Name 'Dauer' -Properties @(
            [ordered]@{ id = 'unit'; value = 'm' },
            [ordered]@{ id = 'decimals'; value = 0 },
            [ordered]@{
                id    = 'thresholds'
                value = [ordered]@{
                    mode  = 'absolute'
                    steps = @(New-ThresholdSteps -Steps @(@{ color = 'text'; value = $null }))
                }
            }
        )),
        (New-FieldOverride -Name 'Letztes Ende' -Properties @(
            [ordered]@{ id = 'unit'; value = 'dateTimeFromNow' },
            [ordered]@{
                id    = 'thresholds'
                value = [ordered]@{
                    mode  = 'absolute'
                    steps = @(New-ThresholdSteps -Steps @(@{ color = '#73BF69'; value = $null }))
                }
            }
        ))
    )

    $pDetails = New-StatPanel -Title $DetailsTitle `
        -Description $DetailsDescription `
        -GridPos $DetailsGridPos `
        -Orientation 'vertical' -ColorMode 'value' -JustifyMode 'auto' `
        -WideLayout $true -TitleSize 12 -ValueSize 14 -ReduceFields '/.*/' `
        -Targets @(
            (New-FluxTarget -RefId 'A' -Query $qPower),
            (New-FluxTarget -RefId 'B' -Query $qCycleKwh),
            (New-FluxTarget -RefId 'C' -Query $qCycleMin),
            (New-FluxTarget -RefId 'D' -Query $qFinished)
        ) -Overrides $detailOverrides

    return @($pStatus, $pDetails)
}

# =========================================================================
# Gerätemengen aus devices.json vorbereiten
# =========================================================================
$climateSensors = @($devices.climateSensors)
$shcClimate = @($climateSensors | Where-Object { $_.bucket -eq 'shcbucket' })
$aqaraSensors = @($climateSensors | Where-Object { $_.bucket -eq 'zigbee2mqtt' })
$trvSensors = @($climateSensors | Where-Object { $_.hasValve -eq $true })
$humiditySensors = @($climateSensors | Where-Object { $_.hasHumidity -eq $true })
$shcHumidity = @($humiditySensors | Where-Object { $_.bucket -eq 'shcbucket' })
$contacts = @($devices.contacts)
$roomContacts = @($contacts | Where-Object { $null -ne $_.matrixRoom -and $_.matrixRoom -ne '' })
$smartPlugs = @($devices.smartPlugs)
$matrixRooms = @($devices.matrixRooms | Sort-Object sortOrder)

$plugWasch = $smartPlugs | Where-Object { $_.canonicalName -eq 'Waschmaschine' } | Select-Object -First 1
$plugCreality = $smartPlugs | Where-Object { $_.canonicalName -eq 'Creality' } | Select-Object -First 1
$otherPlugs = @($smartPlugs | Where-Object { $_.canonicalName -notin @('Waschmaschine', 'Creality') })

$sensorById = @{}
foreach ($s in $climateSensors) { $sensorById[$s.deviceId] = $s }

# =========================================================================
# ROW 1: Auf einen Blick (collapsed: false)
# =========================================================================
$row1 = New-RowPanel -Title 'Auf einen Blick' -Y 0 -Collapsed $false

$washPanels = New-WasherStatusPanels -Plug $plugWasch
$pWashStatus = $washPanels[0]
$pWashDetails = $washPanels[1]

$washStartW = [double]$plugWasch.applianceConfig.startThresholdW
$washStopW = [double]$plugWasch.applianceConfig.stopThresholdW
$washDevId = $plugWasch.deviceId
$qWash6h = @"
from(bucket: "shcbucket")
  |> range(start: v.timeRangeStart, stop: v.timeRangeStop)
  |> filter(fn: (r) => r["_measurement"] == "powerMeter" and r["_field"] == "power" and r["deviceId"] == "$washDevId")
  |> aggregateWindow(every: v.windowPeriod, fn: mean, createEmpty: false)
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value), _field: "Waschmaschine" }))
  |> group()
  |> sort(columns: ["_field", "_time"])
  |> group(columns: ["_field"])
  |> yield(name: "mean")
"@
$pWashCurve = New-TimeseriesPanel -Title 'Waschmaschine — 6h Leistung' `
    -Description "Leistungsaufnahme der letzten 6 Stunden inkl. Schwellenwerte ($washStopW W / $washStartW W)" `
    -GridPos @{ x = 0; y = 6; w = 10; h = 7 } `
    -Targets @((New-FluxTarget -RefId 'A' -Query $qWash6h)) `
    -Unit 'watt' -Min 0 -TimeFrom '6h' `
    -ThresholdStyleMode 'dashed' `
    -ThresholdSteps @(
        @{ color = 'green'; value = $null },
        @{ color = 'yellow'; value = $washStopW },
        @{ color = 'orange'; value = $washStartW }
    ) `
    -Overrides @((New-ColorOverride -Name $plugWasch.canonicalName -HexColor $plugWasch.color))

$crealityPanels = New-WasherStatusPanels -Plug $plugCreality `
    -StatusTitle 'Creality (3D-Drucker)' `
    -DetailsTitle 'Creality — Daten' `
    -StatusGridPos @{ x = 10; y = 1; w = 6; h = 2 } `
    -DetailsGridPos @{ x = 10; y = 3; w = 6; h = 4 } `
    -StatusValueSize 26 `
    -StatusDescription 'Aktueller Druckzustand (Aus / Bereit / Druckt / Fertig)' `
    -DetailsDescription 'Aktuelle Leistung, Druckzyklus-Energie, Dauer und letztes Druckende'
$pCreality = $crealityPanels[0]
$pCrealityDetails = $crealityPanels[1]

$otherPlugRows = ($otherPlugs | ForEach-Object {
    "  { deviceId: `"$($_.deviceId)`", name: `"$($_.canonicalName)`", available: -1.0, switchOn: -1.0, power: -1.0 }"
}) -join ",`n"
$otherPlugFilter = New-FluxDeviceIdOrExpr -DeviceIds @($otherPlugs | ForEach-Object { $_.deviceId })
$qOtherPlugs = @"
import "array"
import "math"

anchor = array.from(rows: [
$otherPlugRows
])

dh = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "deviceHealth" and r["_field"] == "available")
  |> filter(fn: (r) =>
$otherPlugFilter)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({ deviceId: r.deviceId, name: "", available: float(v: r._value), switchOn: -1.0, power: -1.0 }))

pmSwitch = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "powerMeter" and r["_field"] == "switchOn")
  |> filter(fn: (r) =>
$otherPlugFilter)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({ deviceId: r.deviceId, name: "", available: -1.0, switchOn: float(v: r._value), power: -1.0 }))

pmPower = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "powerMeter" and r["_field"] == "power")
  |> filter(fn: (r) =>
$otherPlugFilter)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({ deviceId: r.deviceId, name: "", available: -1.0, switchOn: -1.0, power: float(v: r._value) }))

union(tables: [anchor, dh, pmSwitch, pmPower])
  |> group(columns: ["deviceId"])
  |> reduce(
    identity: { name: "", available: -1.0, switchOn: -1.0, power: -1.0 },
    fn: (r, accumulator) => ({
      name: if r.name != "" then r.name else accumulator.name,
      available: if r.available >= 0.0 then r.available else accumulator.available,
      switchOn: if r.switchOn >= 0.0 then r.switchOn else accumulator.switchOn,
      power: if r.power >= 0.0 then r.power else accumulator.power
    })
  )
  |> map(fn: (r) => ({
    _time: now(),
    _field: r.name,
    _value:
      if r.available == 0.0 then "Nicht erreichbar"
      else if r.switchOn == 0.0 then "Aus"
      else if r.switchOn == 1.0 and r.power >= 0.0 then "Ein (" + string(v: math.round(x: r.power * 10.0) / 10.0) + " W)"
      else if r.switchOn == 1.0 then "Ein"
      else "–"
  }))
  |> group()
  |> sort(columns: ["_field"])
  |> group(columns: ["_field"])
"@
$plugStatusMappings = @(
    [ordered]@{
        options = [ordered]@{
            'Aus'              = [ordered]@{ color = '#6E7681'; index = 0 }
            'Nicht erreichbar' = [ordered]@{ color = '#EAB839'; index = 1 }
            '–'                = [ordered]@{ color = '#4A5568'; index = 2 }
        }
        type    = 'value'
    },
    [ordered]@{
        options = [ordered]@{
            pattern = '^Ein.*'
            result  = [ordered]@{ color = '#37872D'; index = 3 }
        }
        type    = 'regex'
    }
)
$pOtherPlugs = New-StatPanel -Title 'Weitere Steckdosen (ZS Kompressor & Springer)' `
    -Description 'Aktueller Schaltzustand, Leistung und Erreichbarkeit für ZS Kompressor und Springer' `
    -GridPos @{ x = 10; y = 7; w = 6; h = 6 } `
    -Orientation 'horizontal' -ReduceFields '/.*/' `
    -Mappings $plugStatusMappings `
    -Targets @((New-FluxTarget -RefId 'A' -Query $qOtherPlugs))

$contactNameFn = New-FluxDeviceNameFn -Items $contacts
$contactBaseFlux = @"
$contactNameFn

base = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "contactStatus" and (r["_field"] == "isOpen" or r["_field"] == "available"))
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> keep(columns: ["deviceId", "_field", "_value"])
  |> map(fn: (r) => ({ deviceId: r.deviceId, name: deviceName(id: r.deviceId), _field: r._field, _value: int(v: r._value) }))
  |> group(columns: ["deviceId", "name"])
  |> pivot(rowKey: ["deviceId", "name"], columnKey: ["_field"], valueColumn: "_value")
  |> group()
  |> sort(columns: ["name"])

anchor = array.from(rows: [{ deviceId: "_none_", openCnt: 0, availCnt: 0, unavailCnt: 0, openNames: "", unavailNames: "" }])

stats = base
  |> map(fn: (r) => ({
    deviceId: r.deviceId,
    openCnt: if exists r.isOpen and r.isOpen == 1 then 1 else 0,
    availCnt: if exists r.available and r.available == 1 then 1 else 0,
    unavailCnt: if not exists r.available or r.available != 1 then 1 else 0,
    openNames: if exists r.isOpen and r.isOpen == 1 then r.name else "",
    unavailNames: if not exists r.available or r.available != 1 then r.name else ""
  }))
"@
$contactReduceBody = @"
union(tables: [anchor, stats])
  |> group()
  |> reduce(
    identity: { openCnt: 0, availCnt: 0, unavailCnt: 0, openNames: "", unavailNames: "" },
    fn: (r, accumulator) => ({
      openCnt: accumulator.openCnt + r.openCnt,
      availCnt: accumulator.availCnt + r.availCnt,
      unavailCnt: accumulator.unavailCnt + r.unavailCnt,
      openNames: if not exists r.openNames or r.openNames == "" then accumulator.openNames else if accumulator.openNames == "" then r.openNames else accumulator.openNames + ", " + r.openNames,
      unavailNames: if not exists r.unavailNames or r.unavailNames == "" then accumulator.unavailNames else if accumulator.unavailNames == "" then r.unavailNames else accumulator.unavailNames + ", " + r.unavailNames
    })
  )
"@

$qDoorsSummary = @"
import "array"
$contactBaseFlux
$contactReduceBody
  |> map(fn: (r) => ({
    _time: now(),
    _value: string(v: r.openCnt) + " offen (von " + string(v: r.availCnt) + " erreichbar)",
    _field: "Status"
  }))
  |> group(columns: ["_field"])
"@
$qDoorsOpen = @"
import "array"
$contactBaseFlux
$contactReduceBody
  |> map(fn: (r) => ({
    _time: now(),
    _value: if r.openCnt > 0 then r.openNames else "Keine",
    _field: "Offen"
  }))
  |> group(columns: ["_field"])
"@
$qDoorsUnavail = @"
import "array"
$contactBaseFlux
$contactReduceBody
  |> map(fn: (r) => ({
    _time: now(),
    _value: if r.unavailCnt > 0 then string(v: r.unavailCnt) + ": " + r.unavailNames else "0",
    _field: "Nicht erreichbar"
  }))
  |> group(columns: ["_field"])
"@

$doorsOverrides = @(
    (New-FieldOverride -Name 'Status' -Properties @(
        [ordered]@{
            id    = 'mappings'
            value = @(
                [ordered]@{
                    options = [ordered]@{
                        pattern = '^0 offen.*'
                        result  = [ordered]@{ color = '#37872D'; index = 0 }
                    }
                    type    = 'regex'
                },
                [ordered]@{
                    options = [ordered]@{
                        pattern = '^[1-9][0-9]* offen.*'
                        result  = [ordered]@{ color = '#F2495C'; index = 1 }
                    }
                    type    = 'regex'
                }
            )
        }
    )),
    (New-FieldOverride -Name 'Offen' -Properties @(
        [ordered]@{
            id    = 'mappings'
            value = @(
                [ordered]@{
                    options = [ordered]@{
                        'Keine' = [ordered]@{ color = '#37872D'; index = 0 }
                    }
                    type    = 'value'
                },
                [ordered]@{
                    options = [ordered]@{
                        pattern = '^.+$'
                        result  = [ordered]@{ color = '#F2495C'; index = 1 }
                    }
                    type    = 'regex'
                }
            )
        }
    )),
    (New-FieldOverride -Name 'Nicht erreichbar' -Properties @(
        [ordered]@{
            id    = 'mappings'
            value = @(
                [ordered]@{
                    options = [ordered]@{
                        '0' = [ordered]@{ color = '#37872D'; index = 0 }
                    }
                    type    = 'value'
                },
                [ordered]@{
                    options = [ordered]@{
                        pattern = '^[1-9].*'
                        result  = [ordered]@{ color = '#EAB839'; index = 1 }
                    }
                    type    = 'regex'
                }
            )
        }
    ))
)

$pDoorsStat = New-StatPanel -Title 'Fenster & Türen' `
    -Description 'Offene und nicht erreichbare Kontakte aus contactStatus (alle 9 Kontakte)' `
    -GridPos @{ x = 16; y = 1; w = 8; h = 6 } `
    -Orientation 'vertical' -JustifyMode 'auto' -WideLayout $true -TitleSize 18 -ValueSize 22 -ReduceFields '/.*/' `
    -Targets @(
        (New-FluxTarget -RefId 'A' -Query $qDoorsSummary),
        (New-FluxTarget -RefId 'B' -Query $qDoorsOpen),
        (New-FluxTarget -RefId 'C' -Query $qDoorsUnavail)
    ) -Overrides $doorsOverrides

$qAlarmTable = @'
armed = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "securityStatus" and r["service"] == "IntrusionDetectionControl" and r["_field"] == "armed")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({
    ord: 1,
    Bereich: "Alarmsystem",
    Status: if int(v: r._value) == 1 then "Scharf" else if int(v: r._value) == 2 then "Aktivierung" else "Unscharf"
  }))

active = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "securityStatus" and r["service"] == "SurveillanceAlarm" and r["_field"] == "alarmActive")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({
    ord: 2,
    Bereich: "Alarmstatus",
    Status: if int(v: r._value) == 1 then "ALARM" else "Kein Alarm"
  }))

presence = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "securityStatus" and r["service"] == "PresenceSimulationConfiguration" and r["_field"] == "presenceSimEnabled")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({
    ord: 3,
    Bereich: "Anwesenheit",
    Status: if int(v: r._value) == 1 then "Aktiv" else "Aus"
  }))

union(tables: [armed, active, presence])
  |> group()
  |> sort(columns: ["ord"])
  |> keep(columns: ["Bereich", "Status"])
'@
$alarmOverrides = @(
    (New-FieldOverride -Name 'Bereich' -Properties @(
        [ordered]@{ id = 'custom.align'; value = 'left' }
    )),
    (New-FieldOverride -Name 'Status' -Properties @(
        [ordered]@{ id = 'custom.align'; value = 'center' },
        [ordered]@{
            id    = 'custom.cellOptions'
            value = [ordered]@{
                mode = 'basic'
                type = 'color-background'
            }
        },
        [ordered]@{
            id    = 'mappings'
            value = @(
                [ordered]@{
                    options = [ordered]@{
                        'Unscharf'    = [ordered]@{ color = '#37872D'; index = 0 }
                        'Scharf'      = [ordered]@{ color = '#3274D9'; index = 1 }
                        'Aktivierung' = [ordered]@{ color = '#FF9830'; index = 2 }
                        'Kein Alarm'  = [ordered]@{ color = '#37872D'; index = 3 }
                        'ALARM'       = [ordered]@{ color = '#F2495C'; index = 4 }
                        'Aus'         = [ordered]@{ color = '#6E7681'; index = 5 }
                        'Aktiv'       = [ordered]@{ color = '#37872D'; index = 6 }
                    }
                    type    = 'value'
                }
            )
        }
    ))
)
$pAlarm = New-TablePanel -Title 'Alarmsystem & Anwesenheit' `
    -Description 'Zustand von Alarmsystem, Sirene und Anwesenheitssimulation' `
    -GridPos @{ x = 16; y = 7; w = 4; h = 6 } `
    -CellHeight 'lg' -ShowHeader $false `
    -Targets @((New-FluxTarget -RefId 'A' -Query $qAlarmTable)) `
    -Overrides $alarmOverrides

$aqTempOrExpr = New-FluxDeviceIdOrExpr -DeviceIds @($aqaraSensors | ForEach-Object { $_.deviceId })
$aqWarnAnchorRows = ($aqaraSensors | ForEach-Object {
    "  { deviceId: `"$($_.deviceId)`", _field: `"seed`", _value: 0.0, ageH: 99999.0 }"
}) -join ",`n"
$healthWarnBase = @"
import "array"

knownAq = array.from(rows: [
$aqWarnAnchorRows
])

aqBase = from(bucket: "zigbee2mqtt")
  |> range(start: -365d)
  |> filter(fn: (r) => r["_field"] == "battery" or r["_field"] == "voltage" or r["_field"] == "linkquality" or r["_field"] == "poweroutagecount" or r["_field"] == "temp")
  |> filter(fn: (r) =>
$aqTempOrExpr)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({
    deviceId: r.deviceId,
    _field: r._field,
    _value: float(v: r._value),
    ageH: float(v: uint(v: now()) - uint(v: r._time)) / 3600000000000.0
  }))

aqWarn = union(tables: [knownAq, aqBase])
  |> group(columns: ["deviceId"])
  |> reduce(
    identity: { bat: -1.0, ageH: 99999.0 },
    fn: (r, accumulator) => ({
      bat: if r._field == "battery" then r._value else accumulator.bat,
      ageH: if r.ageH < accumulator.ageH then r.ageH else accumulator.ageH
    })
  )
  |> group()
  |> map(fn: (r) => ({ deviceId: r.deviceId, warn: if r.ageH > 6.0 or r.bat < 25.0 then 1 else 0 }))
  |> filter(fn: (r) => r.warn == 1)
  |> keep(columns: ["deviceId", "warn"])

shcWarn = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "deviceHealth" and (r["_field"] == "available" or r["_field"] == "faultCount"))
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> keep(columns: ["deviceId", "_field", "_value"])
  |> map(fn: (r) => ({ deviceId: r.deviceId, _field: r._field, _value: int(v: r._value) }))
  |> group(columns: ["deviceId"])
  |> pivot(rowKey: ["deviceId"], columnKey: ["_field"], valueColumn: "_value")
  |> group()
  |> map(fn: (r) => ({
    deviceId: r.deviceId,
    warn: if (exists r.available and r.available == 0) or (exists r.faultCount and r.faultCount > 0) then 1 else 0
  }))
  |> filter(fn: (r) => r.warn == 1)

zeroAnchor = array.from(rows: [{ deviceId: "_none_", warn: 0 }])
"@

$qHealthTable = @"
$healthWarnBase

totRow = union(tables: [zeroAnchor, aqWarn, shcWarn])
  |> group()
  |> sum(column: "warn")
  |> map(fn: (r) => ({ ord: 1, Bereich: "Gesamt", Anzahl: int(v: r.warn) }))

shcRow = union(tables: [zeroAnchor, shcWarn])
  |> group()
  |> sum(column: "warn")
  |> map(fn: (r) => ({ ord: 2, Bereich: "Bosch SHC", Anzahl: int(v: r.warn) }))

aqRow = union(tables: [zeroAnchor, aqWarn])
  |> group()
  |> sum(column: "warn")
  |> map(fn: (r) => ({ ord: 3, Bereich: "Aqara", Anzahl: int(v: r.warn) }))

union(tables: [totRow, shcRow, aqRow])
  |> group()
  |> sort(columns: ["ord"])
  |> keep(columns: ["Bereich", "Anzahl"])
"@

$healthOverrides = @(
    (New-FieldOverride -Name 'Bereich' -Properties @(
        [ordered]@{ id = 'custom.align'; value = 'left' }
    )),
    (New-FieldOverride -Name 'Anzahl' -Properties @(
        [ordered]@{ id = 'custom.align'; value = 'center' },
        [ordered]@{ id = 'decimals'; value = 0 },
        [ordered]@{
            id    = 'custom.cellOptions'
            value = [ordered]@{
                mode = 'basic'
                type = 'color-background'
            }
        },
        [ordered]@{
            id    = 'thresholds'
            value = [ordered]@{
                mode  = 'absolute'
                steps = @(New-ThresholdSteps -Steps @(
                    @{ color = '#37872D'; value = $null },
                    @{ color = '#EAB839'; value = 1 },
                    @{ color = '#F2495C'; value = 3 }
                ))
            }
        }
    ))
)

$pHealthStat = New-TablePanel -Title 'Auffällige Geräte' `
    -Description 'Summe nicht erreichbarer/gestörter SHC-Geräte (deviceHealth) und überfälliger/batterieschwacher Aqara-Sensoren (> 6 h oder < 25 %)' `
    -GridPos @{ x = 20; y = 7; w = 4; h = 6 } `
    -CellHeight 'lg' -ShowHeader $false `
    -Targets @((New-FluxTarget -RefId 'A' -Query $qHealthTable)) `
    -Overrides $healthOverrides

# =========================================================================
# ROW 2: Heizung & Raumklima (collapsed: false)
# =========================================================================
$row2 = New-RowPanel -Title 'Heizung & Raumklima' -Y 13 -Collapsed $false

# --- Raum-Matrix (11 Klimaräume) ---
$matrixOrderRows = ($matrixRooms | ForEach-Object {
    "  { Sortierung: $($_.sortOrder), Raum: `"$($_.matrixRoom)`" }"
}) -join ",`n"
$qMatrixRooms = @"
import "array"
array.from(rows: [
$matrixOrderRows
])
"@

# Ist °C: aus devices.json matrixRooms abgeleitet (24h-Frischeregel, Raumthermostat primär in E2 Wohn-/Eßzimmer)
$shcPrimaryItems = [System.Collections.Generic.List[object]]::new()
$shcDualFallbackItems = [System.Collections.Generic.List[object]]::new()
$shcMultiFallbackRooms = [System.Collections.Generic.List[object]]::new()
$aqaraRoomItems = [System.Collections.Generic.List[object]]::new()

foreach ($mr in $matrixRooms) {
    $prim = $sensorById[$mr.primaryTempId]
    if ($prim.bucket -eq 'shcbucket') {
        $shcPrimaryItems.Add([pscustomobject]@{ deviceId = $prim.deviceId; room = $mr.matrixRoom })
    } elseif ($prim.bucket -eq 'zigbee2mqtt') {
        $aqaraRoomItems.Add([pscustomobject]@{ deviceId = $prim.deviceId; room = $mr.matrixRoom })
    }
    $fbs = @($mr.fallbackTempIds)
    if ($fbs.Count -eq 1) {
        $shcDualFallbackItems.Add([pscustomobject]@{ deviceId = $fbs[0]; room = $mr.matrixRoom })
    } elseif ($fbs.Count -gt 1) {
        $shcMultiFallbackRooms.Add([pscustomobject]@{ room = $mr.matrixRoom; ids = $fbs })
    }
}

$fnPrimaryShc = New-FluxDeviceNameFn -Items @($shcPrimaryItems) -FnName 'roomPrimaryShc' -NameProp 'room' -FallbackExpr '""'
$fnFallbackShc = New-FluxDeviceNameFn -Items @($shcDualFallbackItems) -FnName 'roomFallbackShc' -NameProp 'room' -FallbackExpr '""'
$fnRoomAqara = New-FluxDeviceNameFn -Items @($aqaraRoomItems) -FnName 'roomAqara' -NameProp 'room' -FallbackExpr '""'

$multiFallbackBlocks = [System.Collections.Generic.List[string]]::new()
$multiFallbackNames = [System.Collections.Generic.List[string]]::new()
for ($mi = 0; $mi -lt $shcMultiFallbackRooms.Count; $mi++) {
    $mf = $shcMultiFallbackRooms[$mi]
    $varName = "fMulti$mi"
    $multiFallbackNames.Add($varName)
    $orExpr = ($mf.ids | ForEach-Object { "r.deviceId == `"$_`"" }) -join ' or '
    $multiFallbackBlocks.Add(@"
$varName = shcBase
  |> filter(fn: (r) => $orExpr)
  |> group()
  |> mean()
  |> map(fn: (r) => ({ Raum: "$($mf.room)", prio: 2, val: float(v: r._value) }))
"@)
}
$unionTables = @('pShc', 'fDual') + @($multiFallbackNames) + @('pAqara')
$qMatrixIst = @"
$fnPrimaryShc

$fnFallbackShc

$fnRoomAqara

shcBase = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "temperature" and r["_field"] == "temp")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> keep(columns: ["_value", "deviceId"])

pShc = shcBase
  |> map(fn: (r) => ({ Raum: roomPrimaryShc(id: r.deviceId), prio: 1, val: float(v: r._value) }))
  |> filter(fn: (r) => r.Raum != "")

fDual = shcBase
  |> map(fn: (r) => ({ Raum: roomFallbackShc(id: r.deviceId), prio: 2, val: float(v: r._value) }))
  |> filter(fn: (r) => r.Raum != "")

$($multiFallbackBlocks -join "`n`n")

pAqara = from(bucket: "zigbee2mqtt")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_field"] == "temp")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ Raum: roomAqara(id: r.deviceId), prio: 1, val: float(v: r._value) }))
  |> filter(fn: (r) => r.Raum != "")

union(tables: [$($unionTables -join ', ')])
  |> group(columns: ["Raum"])
  |> sort(columns: ["prio"], desc: false)
  |> first(column: "val")
  |> map(fn: (r) => ({ Raum: r.Raum, "Ist °C": r.val }))
  |> group()
  |> keep(columns: ["Raum", "Ist °C"])
"@

$qMatrixSoll = @'
from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "roomClimate" and r["_field"] == "setpoint")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ Raum: r.room, "Soll °C": float(v: r._value) }))
  |> group()
  |> keep(columns: ["Raum", "Soll °C"])
'@

$valveRoomPairs = [System.Collections.Generic.List[object]]::new()
foreach ($mr in $matrixRooms) {
    foreach ($vid in $mr.valveIds) {
        $valveRoomPairs.Add([pscustomobject]@{ deviceId = $vid; room = $mr.matrixRoom })
    }
}
$fnValveRoom = New-FluxDeviceNameFn -Items @($valveRoomPairs) -FnName 'valveRoom' -NameProp 'room' -FallbackExpr '""'
$qMatrixValve = @"
$fnValveRoom

from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "valveTappetState" and r["_field"] == "position")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ Raum: valveRoom(id: r.deviceId), _value: float(v: r._value) }))
  |> filter(fn: (r) => r.Raum != "")
  |> group(columns: ["Raum"])
  |> max()
  |> map(fn: (r) => ({ Raum: r.Raum, "Ventil %": r._value }))
  |> group()
  |> keep(columns: ["Raum", "Ventil %"])
"@

$qMatrixDemand = @'
from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "roomClimate" and (r["_field"] == "hasDemand" or r["_field"] == "boostMode" or r["_field"] == "ventilationMode" or r["_field"] == "summerMode"))
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> keep(columns: ["room", "_field", "_value"])
  |> map(fn: (r) => ({ room: r.room, _field: r._field, _value: int(v: r._value) }))
  |> group(columns: ["room"])
  |> pivot(rowKey: ["room"], columnKey: ["_field"], valueColumn: "_value")
  |> group()
  |> map(fn: (r) => ({
    Raum: r.room,
    Heizbedarf:
      if exists r.boostMode and r.boostMode == 1 then "Boost"
      else if exists r.ventilationMode and r.ventilationMode == 1 then "Lüften"
      else if exists r.summerMode and r.summerMode == 1 then "Sommer"
      else if exists r.hasDemand and r.hasDemand == 1 then "Aktiv"
      else "Aus"
  }))
  |> group()
  |> keep(columns: ["Raum", "Heizbedarf"])
'@

$shcHumPairs = @($matrixRooms | Where-Object { $null -ne $_.humidityId -and $sensorById[$_.humidityId].bucket -eq 'shcbucket' } | ForEach-Object {
    [pscustomobject]@{ deviceId = $_.humidityId; room = $_.matrixRoom }
})
$aqHumPairs = @($matrixRooms | Where-Object { $null -ne $_.humidityId -and $sensorById[$_.humidityId].bucket -eq 'zigbee2mqtt' } | ForEach-Object {
    [pscustomobject]@{ deviceId = $_.humidityId; room = $_.matrixRoom }
})
$fnHumShc = New-FluxDeviceNameFn -Items $shcHumPairs -FnName 'humRoomShc' -NameProp 'room' -FallbackExpr '""'
$fnHumAq = New-FluxDeviceNameFn -Items $aqHumPairs -FnName 'humRoomAq' -NameProp 'room' -FallbackExpr '""'
$qMatrixHumidity = @"
$fnHumShc

$fnHumAq

shcHum = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "humidity" and r["_field"] == "humidity")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ Raum: humRoomShc(id: r.deviceId), val: float(v: r._value) }))
  |> filter(fn: (r) => r.Raum != "")

aqHum = from(bucket: "zigbee2mqtt")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_field"] == "humidity")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ Raum: humRoomAq(id: r.deviceId), val: float(v: r._value) }))
  |> filter(fn: (r) => r.Raum != "")

union(tables: [shcHum, aqHum])
  |> group(columns: ["Raum"])
  |> first(column: "val")
  |> map(fn: (r) => ({ Raum: r.Raum, "Feuchte %": r.val }))
  |> group()
  |> keep(columns: ["Raum", "Feuchte %"])
"@

$fnContactRoom = New-FluxDeviceNameFn -Items $roomContacts -FnName 'contactRoom' -NameProp 'matrixRoom' -FallbackExpr '""'
$qMatrixWindow = @"
$fnContactRoom

from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "contactStatus" and r["_field"] == "state")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ Raum: contactRoom(id: r.deviceId), Fenster: r._value }))
  |> filter(fn: (r) => r.Raum != "")
  |> group()
  |> keep(columns: ["Raum", "Fenster"])
"@

$matrixTransformations = @(
    [ordered]@{
        id      = 'joinByField'
        options = [ordered]@{
            byField = 'Raum'
            mode    = 'outer'
        }
    },
    [ordered]@{
        id      = 'calculateField'
        options = [ordered]@{
            alias         = 'Diff °C'
            binary        = [ordered]@{
                left     = 'Ist °C'
                operator = '-'
                right    = 'Soll °C'
            }
            mode          = 'binary'
            replaceFields = $false
        }
    },
    [ordered]@{
        id      = 'sortBy'
        options = [ordered]@{
            fields = [ordered]@{}
            sort   = @(
                [ordered]@{
                    desc  = $false
                    field = 'Sortierung'
                }
            )
        }
    },
    [ordered]@{
        id      = 'organize'
        options = [ordered]@{
            excludeByName = [ordered]@{
                Sortierung = $true
            }
            indexByName   = [ordered]@{
                Raum        = 0
                'Ist °C'    = 1
                'Soll °C'   = 2
                'Diff °C'   = 3
                'Ventil %'  = 4
                Heizbedarf  = 5
                'Feuchte %' = 6
                Fenster     = 7
            }
            renameByName  = [ordered]@{}
        }
    }
)

$matrixOverrides = @(
    (New-FieldOverride -Name 'Raum' -Properties @(
        [ordered]@{ id = 'custom.width'; value = 190 }
    )),
    (New-FieldOverride -Name 'Ist °C' -Properties @(
        [ordered]@{ id = 'unit'; value = 'celsius' },
        [ordered]@{ id = 'decimals'; value = 1 }
    )),
    (New-FieldOverride -Name 'Soll °C' -Properties @(
        [ordered]@{ id = 'unit'; value = 'celsius' },
        [ordered]@{ id = 'decimals'; value = 1 }
    )),
    (New-FieldOverride -Name 'Diff °C' -Properties @(
        [ordered]@{ id = 'unit'; value = 'celsius' },
        [ordered]@{ id = 'decimals'; value = 1 },
        [ordered]@{
            id    = 'custom.cellOptions'
            value = [ordered]@{ type = 'color-text' }
        },
        [ordered]@{
            id    = 'thresholds'
            value = [ordered]@{
                mode  = 'absolute'
                steps = (New-ThresholdSteps -Steps @(
                    @{ color = '#5794F2'; value = $null },
                    @{ color = '#73BF69'; value = -0.5 },
                    @{ color = '#FF9830'; value = 0.8 },
                    @{ color = '#F2495C'; value = 2.0 }
                ))
            }
        }
    )),
    (New-FieldOverride -Name 'Ventil %' -Properties @(
        [ordered]@{ id = 'unit'; value = 'percent' },
        [ordered]@{ id = 'min'; value = 0 },
        [ordered]@{ id = 'max'; value = 100 },
        [ordered]@{ id = 'decimals'; value = 0 },
        [ordered]@{
            id    = 'custom.cellOptions'
            value = [ordered]@{ mode = 'gradient'; type = 'gauge' }
        },
        [ordered]@{
            id    = 'thresholds'
            value = [ordered]@{
                mode  = 'absolute'
                steps = (New-ThresholdSteps -Steps @(
                    @{ color = '#37872D'; value = $null },
                    @{ color = '#EAB839'; value = 35 },
                    @{ color = '#F2495C'; value = 75 }
                ))
            }
        }
    )),
    (New-FieldOverride -Name 'Heizbedarf' -Properties @(
        [ordered]@{
            id    = 'custom.cellOptions'
            value = [ordered]@{ type = 'color-background' }
        },
        [ordered]@{
            id    = 'mappings'
            value = @(
                [ordered]@{
                    options = [ordered]@{
                        'Aus'    = [ordered]@{ color = '#37474F'; index = 0 }
                        'Aktiv'  = [ordered]@{ color = '#FF9830'; index = 1 }
                        'Boost'  = [ordered]@{ color = '#F2495C'; index = 2 }
                        'Lüften' = [ordered]@{ color = '#3274D9'; index = 3 }
                        'Sommer' = [ordered]@{ color = '#6E7681'; index = 4 }
                    }
                    type    = 'value'
                }
            )
        }
    )),
    (New-FieldOverride -Name 'Feuchte %' -Properties @(
        [ordered]@{ id = 'unit'; value = 'humidity' },
        [ordered]@{ id = 'decimals'; value = 1 },
        [ordered]@{
            id    = 'custom.cellOptions'
            value = [ordered]@{ type = 'color-text' }
        },
        [ordered]@{
            id    = 'thresholds'
            value = [ordered]@{
                mode  = 'absolute'
                steps = (New-ThresholdSteps -Steps @(
                    @{ color = '#FF9830'; value = $null },
                    @{ color = '#73BF69'; value = 40 },
                    @{ color = '#EAB839'; value = 60 },
                    @{ color = '#F2495C'; value = 70 }
                ))
            }
        }
    )),
    (New-FieldOverride -Name 'Fenster' -Properties @(
        [ordered]@{
            id    = 'custom.cellOptions'
            value = [ordered]@{ type = 'color-background' }
        },
        [ordered]@{
            id    = 'mappings'
            value = @(
                [ordered]@{
                    options = [ordered]@{
                        'CLOSED'      = [ordered]@{ color = '#37872D'; index = 0; text = 'Zu' }
                        'OPEN'        = [ordered]@{ color = '#F2495C'; index = 1; text = 'Offen' }
                        'UNAVAILABLE' = [ordered]@{ color = '#EAB839'; index = 2; text = 'Nicht erreichbar' }
                    }
                    type    = 'value'
                }
            )
        }
    ))
)

$pMatrix = New-TablePanel -Title 'Raum-Matrix (11 Klimaräume)' `
    -Description 'Live-Übersicht aller 11 Klimaräume in Stockwerksreihenfolge (24h-Frischeregel für Aqara, Raumthermostat primär in E2 Wohn-/Eßzimmer)' `
    -GridPos @{ x = 0; y = 14; w = 24; h = 13 } `
    -Targets @(
        (New-FluxTarget -RefId 'A' -Query $qMatrixRooms),
        (New-FluxTarget -RefId 'B' -Query $qMatrixIst),
        (New-FluxTarget -RefId 'C' -Query $qMatrixSoll),
        (New-FluxTarget -RefId 'D' -Query $qMatrixValve),
        (New-FluxTarget -RefId 'E' -Query $qMatrixDemand),
        (New-FluxTarget -RefId 'F' -Query $qMatrixHumidity),
        (New-FluxTarget -RefId 'G' -Query $qMatrixWindow)
    ) `
    -Transformations $matrixTransformations -Overrides $matrixOverrides

# --- Temperatur-Verlauf (17 Fühler) ---
$allTempNameFn = New-FluxDeviceNameFn -Items $climateSensors
$shcTempOrExpr = New-FluxDeviceIdOrExpr -DeviceIds @($shcClimate | ForEach-Object { $_.deviceId })
$qTempHistory = @"
$allTempNameFn

shc = from(bucket: "shcbucket")
  |> range(start: v.timeRangeStart, stop: v.timeRangeStop)
  |> filter(fn: (r) => r["_measurement"] == "temperature" and r["_field"] == "temp")
  |> filter(fn: (r) =>
$shcTempOrExpr)
  |> aggregateWindow(every: v.windowPeriod, fn: mean, createEmpty: false)
  |> keep(columns: ["_time", "_value", "deviceId"])

aqara = from(bucket: "zigbee2mqtt")
  |> range(start: v.timeRangeStart, stop: v.timeRangeStop)
  |> filter(fn: (r) => r["_field"] == "temp")
  |> filter(fn: (r) =>
$aqTempOrExpr)
  |> aggregateWindow(every: v.windowPeriod, fn: mean, createEmpty: false)
  |> keep(columns: ["_time", "_value", "deviceId"])

union(tables: [shc, aqara])
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value), _field: deviceName(id: r.deviceId) }))
  |> group()
  |> sort(columns: ["_field", "_time"])
  |> group(columns: ["_field"])
  |> yield(name: "mean")
"@
$tempOverrides = @($climateSensors | Sort-Object canonicalName | ForEach-Object {
    New-ColorOverride -Name $_.canonicalName -HexColor $_.color
})
$pTempHistory = New-TimeseriesPanel -Title 'Temperatur-Verlauf' `
    -Description 'Alle 17 Temperaturfühler (11 Bosch SHC + 6 Aqara) mit kanonischen Namen und festen Farben' `
    -GridPos @{ x = 0; y = 27; w = 24; h = 14 } `
    -Targets @((New-FluxTarget -RefId 'A' -Query $qTempHistory)) `
    -Unit 'celsius' -Overrides $tempOverrides

# --- Ventilstellung (10 TRVs) ---
$valveNameFn = New-FluxDeviceNameFn -Items $trvSensors
$valveOrExpr = New-FluxDeviceIdOrExpr -DeviceIds @($trvSensors | ForEach-Object { $_.deviceId })
$qValveHistory = @"
$valveNameFn

from(bucket: "shcbucket")
  |> range(start: v.timeRangeStart, stop: v.timeRangeStop)
  |> filter(fn: (r) => r["_measurement"] == "valveTappetState" and r["_field"] == "position")
  |> filter(fn: (r) =>
$valveOrExpr)
  |> aggregateWindow(every: v.windowPeriod, fn: last, createEmpty: false)
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value), _field: deviceName(id: r.deviceId) }))
  |> group()
  |> sort(columns: ["_field", "_time"])
  |> group(columns: ["_field"])
  |> yield(name: "last")
"@
$valveOverrides = @($trvSensors | Sort-Object canonicalName | ForEach-Object {
    New-ColorOverride -Name $_.canonicalName -HexColor $_.color
})
$pValveHistory = New-TimeseriesPanel -Title 'Ventilstellung' `
    -Description 'Ventilöffnung aller 10 Heizkörperthermostate (0–100 %)' `
    -GridPos @{ x = 0; y = 41; w = 12; h = 12 } `
    -Targets @((New-FluxTarget -RefId 'A' -Query $qValveHistory)) `
    -Unit 'percent' -Min 0 -Max 100 -Overrides $valveOverrides

# --- Luftfeuchtigkeit (7 Feuchtefühler, Komfortzone 40–60 %) ---
$humNameFn = New-FluxDeviceNameFn -Items $humiditySensors
$shcHumOrExpr = New-FluxDeviceIdOrExpr -DeviceIds @($shcHumidity | ForEach-Object { $_.deviceId })
$qHumHistory = @"
$humNameFn

shc = from(bucket: "shcbucket")
  |> range(start: v.timeRangeStart, stop: v.timeRangeStop)
  |> filter(fn: (r) => r["_measurement"] == "humidity" and r["_field"] == "humidity")
  |> filter(fn: (r) =>
$shcHumOrExpr)
  |> aggregateWindow(every: v.windowPeriod, fn: mean, createEmpty: false)
  |> keep(columns: ["_time", "_value", "deviceId"])

aqara = from(bucket: "zigbee2mqtt")
  |> range(start: v.timeRangeStart, stop: v.timeRangeStop)
  |> filter(fn: (r) => r["_field"] == "humidity")
  |> filter(fn: (r) =>
$aqTempOrExpr)
  |> aggregateWindow(every: v.windowPeriod, fn: mean, createEmpty: false)
  |> keep(columns: ["_time", "_value", "deviceId"])

union(tables: [shc, aqara])
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value), _field: deviceName(id: r.deviceId) }))
  |> group()
  |> sort(columns: ["_field", "_time"])
  |> group(columns: ["_field"])
  |> yield(name: "mean")
"@
$humOverrides = @($humiditySensors | Sort-Object canonicalName | ForEach-Object {
    New-ColorOverride -Name $_.canonicalName -HexColor $_.color
})
$pHumHistory = New-TimeseriesPanel -Title 'Luftfeuchtigkeit' `
    -Description 'Alle 7 Feuchtesensoren inkl. hinterlegter Komfortzone 40–60 %' `
    -GridPos @{ x = 12; y = 41; w = 12; h = 12 } `
    -Targets @((New-FluxTarget -RefId 'A' -Query $qHumHistory)) `
    -Unit 'humidity' -Min 0 -Max 100 `
    -ThresholdStyleMode 'area' `
    -ThresholdSteps @(
        @{ color = 'orange'; value = $null },
        @{ color = 'green'; value = 40 },
        @{ color = 'orange'; value = 60 },
        @{ color = 'red'; value = 70 }
    ) `
    -Overrides $humOverrides

# =========================================================================
# ROW 3: Energie & Verbraucher (collapsed: true, Unter-Panels in row.panels)
# =========================================================================
$plugNameFn = New-FluxDeviceNameFn -Items $smartPlugs
$plugOrExpr = New-FluxDeviceIdOrExpr -DeviceIds @($smartPlugs | ForEach-Object { $_.deviceId })
$plugColorOverrides = @($smartPlugs | Sort-Object canonicalName | ForEach-Object {
    New-ColorOverride -Name $_.canonicalName -HexColor $_.color
})

$qPlugPowerTs = @"
$plugNameFn

from(bucket: "shcbucket")
  |> range(start: v.timeRangeStart, stop: v.timeRangeStop)
  |> filter(fn: (r) => r["_measurement"] == "powerMeter" and r["_field"] == "power")
  |> filter(fn: (r) =>
$plugOrExpr)
  |> aggregateWindow(every: v.windowPeriod, fn: mean, createEmpty: false)
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value), _field: deviceName(id: r.deviceId) }))
  |> group()
  |> sort(columns: ["_field", "_time"])
  |> group(columns: ["_field"])
  |> yield(name: "mean")
"@
$pPlugPowerTs = New-TimeseriesPanel -Title 'Leistungsverlauf (W)' `
    -Description 'Momentane Leistungsaufnahme aller 4 Smart-Steckdosen' `
    -GridPos @{ x = 0; y = 54; w = 12; h = 10 } `
    -Targets @((New-FluxTarget -RefId 'A' -Query $qPlugPowerTs)) `
    -Unit 'watt' -Min 0 -Overrides $plugColorOverrides

$qPlugEnergyTs = @"
$plugNameFn

from(bucket: "shcbucket")
  |> range(start: v.timeRangeStart, stop: v.timeRangeStop)
  |> filter(fn: (r) => r["_measurement"] == "powerMeter" and r["_field"] == "energyWh")
  |> filter(fn: (r) =>
$plugOrExpr)
  |> aggregateWindow(every: 1h, fn: last, createEmpty: false)
  |> difference(nonNegative: true)
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value) / 1000.0, _field: deviceName(id: r.deviceId) }))
  |> group()
  |> sort(columns: ["_field", "_time"])
  |> group(columns: ["_field"])
  |> yield(name: "energy_kwh")
"@
$pPlugEnergyTs = New-TimeseriesPanel -Title 'Energieverbrauch je Zeitraum (kWh)' `
    -Description 'Stündlicher Energieverbrauch aus Zählerdifferenz (geschützt gegen Zähler-Rücksetzungen)' `
    -GridPos @{ x = 12; y = 54; w = 12; h = 10 } `
    -Targets @((New-FluxTarget -RefId 'A' -Query $qPlugEnergyTs)) `
    -Unit 'kwatth' -Min 0 -DrawStyle 'bars' -FillOpacity 65 `
    -LegendCalcs @('sum', 'lastNotNull', 'max') -Overrides $plugColorOverrides

# Verbraucher-Übersicht (Table)
$plugOrderIdx = 1
$plugSeedLines = [System.Collections.Generic.List[string]]::new()
$plugSwitchAnchorLines = [System.Collections.Generic.List[string]]::new()
foreach ($plug in $smartPlugs) {
    $plugSeedLines.Add("  { Sortierung: $plugOrderIdx, Verbraucher: `"$($plug.canonicalName)`", Raum: `"$($plug.room)`" }")
    $plugSwitchAnchorLines.Add("  { deviceId: `"$($plug.deviceId)`", name: `"$($plug.canonicalName)`", available: -1.0, switchOn: -1.0 }")
    $plugOrderIdx++
}
$qPlugTableSeed = @"
import "array"
array.from(rows: [
$($plugSeedLines -join ",`n")
])
"@
$qPlugTableSwitch = @"
import "array"

anchor = array.from(rows: [
$($plugSwitchAnchorLines -join ",`n")
])

dh = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "deviceHealth" and r["_field"] == "available")
  |> filter(fn: (r) =>
$plugOrExpr)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({ deviceId: r.deviceId, name: "", available: float(v: r._value), switchOn: -1.0 }))

pm = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "powerMeter" and r["_field"] == "switchOn")
  |> filter(fn: (r) =>
$plugOrExpr)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({ deviceId: r.deviceId, name: "", available: -1.0, switchOn: float(v: r._value) }))

union(tables: [anchor, dh, pm])
  |> group(columns: ["deviceId"])
  |> reduce(
    identity: { name: "", available: -1.0, switchOn: -1.0 },
    fn: (r, accumulator) => ({
      name: if r.name != "" then r.name else accumulator.name,
      available: if r.available >= 0.0 then r.available else accumulator.available,
      switchOn: if r.switchOn >= 0.0 then r.switchOn else accumulator.switchOn
    })
  )
  |> map(fn: (r) => ({
    Verbraucher: r.name,
    Schaltzustand:
      if r.available == 0.0 then "Nicht erreichbar"
      else if r.switchOn == 1.0 then "Ein"
      else if r.switchOn == 0.0 then "Aus"
      else "–"
  }))
  |> group()
  |> keep(columns: ["Verbraucher", "Schaltzustand"])
"@
$qPlugTablePower = @"
$plugNameFn

from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "powerMeter" and r["_field"] == "power")
  |> filter(fn: (r) =>
$plugOrExpr)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ Verbraucher: deviceName(id: r.deviceId), "Leistung (W)": float(v: r._value) }))
  |> group()
  |> keep(columns: ["Verbraucher", "Leistung (W)"])
"@
$qPlugTableState = @"
$plugNameFn

from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "stateText")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ Verbraucher: deviceName(id: r.deviceId), Zustand: r._value }))
  |> group()
  |> keep(columns: ["Verbraucher", "Zustand"])
"@
$qPlugTableCycleKwh = @"
$plugNameFn

from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "cycleEnergyWh")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ Verbraucher: deviceName(id: r.deviceId), "Letzter Zyklus (kWh)": float(v: r._value) / 1000.0 }))
  |> group()
  |> keep(columns: ["Verbraucher", "Letzter Zyklus (kWh)"])
"@
$qPlugTableCycleMin = @"
$plugNameFn

from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "cycleDurationMin")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ Verbraucher: deviceName(id: r.deviceId), "Letzter Zyklus (Min.)": float(v: r._value) }))
  |> group()
  |> keep(columns: ["Verbraucher", "Letzter Zyklus (Min.)"])
"@
$qPlugTableTotalKwh = @"
$plugNameFn

from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "powerMeter" and r["_field"] == "energyWh")
  |> filter(fn: (r) =>
$plugOrExpr)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ Verbraucher: deviceName(id: r.deviceId), "Gesamt (kWh)": float(v: r._value) / 1000.0 }))
  |> group()
  |> keep(columns: ["Verbraucher", "Gesamt (kWh)"])
"@

$plugTableTransformations = @(
    [ordered]@{
        id      = 'joinByField'
        options = [ordered]@{
            byField = 'Verbraucher'
            mode    = 'outer'
        }
    },
    [ordered]@{
        id      = 'sortBy'
        options = [ordered]@{
            fields = [ordered]@{}
            sort   = @(@{ desc = $false; field = 'Sortierung' })
        }
    },
    [ordered]@{
        id      = 'organize'
        options = [ordered]@{
            excludeByName = [ordered]@{ Sortierung = $true }
            indexByName   = [ordered]@{
                Verbraucher             = 0
                Raum                    = 1
                Schaltzustand           = 2
                'Leistung (W)'          = 3
                Zustand                 = 4
                'Letzter Zyklus (kWh)'  = 5
                'Letzter Zyklus (Min.)' = 6
                'Gesamt (kWh)'          = 7
            }
            renameByName  = [ordered]@{}
        }
    }
)
$plugTableOverrides = @(
    (New-FieldOverride -Name 'Schaltzustand' -Properties @(
        [ordered]@{
            id    = 'custom.cellOptions'
            value = [ordered]@{ type = 'color-background' }
        },
        [ordered]@{
            id    = 'mappings'
            value = @(
                [ordered]@{
                    options = [ordered]@{
                        'Ein'              = [ordered]@{ color = '#37872D'; index = 0 }
                        'Aus'              = [ordered]@{ color = '#6E7681'; index = 1 }
                        'Nicht erreichbar' = [ordered]@{ color = '#EAB839'; index = 2 }
                    }
                    type    = 'value'
                }
            )
        }
    )),
    (New-FieldOverride -Name 'Leistung (W)' -Properties @(
        [ordered]@{ id = 'unit'; value = 'watt' },
        [ordered]@{ id = 'decimals'; value = 1 }
    )),
    (New-FieldOverride -Name 'Letzter Zyklus (kWh)' -Properties @(
        [ordered]@{ id = 'unit'; value = 'kwatth' },
        [ordered]@{ id = 'decimals'; value = 3 }
    )),
    (New-FieldOverride -Name 'Letzter Zyklus (Min.)' -Properties @(
        [ordered]@{ id = 'unit'; value = 'm' },
        [ordered]@{ id = 'decimals'; value = 0 }
    )),
    (New-FieldOverride -Name 'Gesamt (kWh)' -Properties @(
        [ordered]@{ id = 'unit'; value = 'kwatth' },
        [ordered]@{ id = 'decimals'; value = 2 }
    ))
)

$pPlugTable = New-TablePanel -Title 'Verbraucher-Übersicht' `
    -Description 'Schaltzustand, aktuelle Leistung, letzter Wasch-/Druckzyklus und Gesamtzählerstand aller 4 Steckdosen' `
    -GridPos @{ x = 0; y = 64; w = 24; h = 7 } `
    -Targets @(
        (New-FluxTarget -RefId 'A' -Query $qPlugTableSeed),
        (New-FluxTarget -RefId 'B' -Query $qPlugTableSwitch),
        (New-FluxTarget -RefId 'C' -Query $qPlugTablePower),
        (New-FluxTarget -RefId 'D' -Query $qPlugTableState),
        (New-FluxTarget -RefId 'E' -Query $qPlugTableCycleKwh),
        (New-FluxTarget -RefId 'F' -Query $qPlugTableCycleMin),
        (New-FluxTarget -RefId 'G' -Query $qPlugTableTotalKwh)
    ) `
    -Transformations $plugTableTransformations -Overrides $plugTableOverrides

$row3 = New-RowPanel -Title 'Energie & Verbraucher' -Y 53 -Collapsed $true `
    -ChildPanels @($pPlugPowerTs, $pPlugEnergyTs, $pPlugTable)

# =========================================================================
# ROW 4: Türen, Fenster & Wetter (collapsed: true, Unter-Panels in row.panels)
# =========================================================================
$contactOrExpr = New-FluxDeviceIdOrExpr -DeviceIds @($contacts | ForEach-Object { $_.deviceId })
$qContactTimeline = @"
$contactNameFn

from(bucket: "shcbucket")
  |> range(start: v.timeRangeStart, stop: v.timeRangeStop)
  |> filter(fn: (r) => r["_measurement"] == "contactStatus" and r["_field"] == "state")
  |> filter(fn: (r) =>
$contactOrExpr)
  |> aggregateWindow(every: v.windowPeriod, fn: last, createEmpty: false)
  |> map(fn: (r) => ({ _time: r._time, _value: r._value, _field: deviceName(id: r.deviceId) }))
  |> group()
  |> sort(columns: ["_field", "_time"])
  |> group(columns: ["_field"])
  |> yield(name: "last")
"@
$pContactTimeline = [ordered]@{
    datasource  = New-DatasourceRef
    description = 'Zustandsverlauf aller 9 Tür- und Fensterkontakte aus contactStatus (inkl. Nicht erreichbar)'
    fieldConfig = [ordered]@{
        defaults  = [ordered]@{
            color      = [ordered]@{ mode = 'fixed' }
            custom     = [ordered]@{
                fillOpacity = 70
                lineWidth   = 0
                spanNulls   = $true
            }
            mappings   = @(
                [ordered]@{
                    options = [ordered]@{
                        'CLOSED'      = [ordered]@{ color = '#37872D'; index = 0; text = 'Zu' }
                        'OPEN'        = [ordered]@{ color = '#F2495C'; index = 1; text = 'Offen' }
                        'UNAVAILABLE' = [ordered]@{ color = '#EAB839'; index = 2; text = 'Nicht erreichbar' }
                    }
                    type    = 'value'
                }
            )
            thresholds = [ordered]@{
                mode  = 'absolute'
                steps = @(New-ThresholdSteps -Steps @(@{ color = 'green'; value = $null }))
            }
        }
        overrides = @()
    }
    gridPos         = @{ x = 0; y = 55; w = 24; h = 9 }
    id              = (Get-NextPanelId)
    options         = [ordered]@{
        alignValue  = 'left'
        legend      = [ordered]@{
            displayMode = 'list'
            placement   = 'bottom'
            showLegend  = $true
        }
        mergeValues = $true
        rowHeight   = 0.9
        showValue   = 'auto'
        tooltip     = [ordered]@{
            mode = 'single'
            sort = 'none'
        }
    }
    targets         = @((New-FluxTarget -RefId 'A' -Query $qContactTimeline))
    title           = 'Tür- und Fenster-Verlauf'
    transformations = @()
    type            = 'state-timeline'
}

$qPressNow = @'
from(bucket: "zigbee2mqtt")
  |> range(start: -2h)
  |> filter(fn: (r) => r["_field"] == "pressure")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> mean()
  |> map(fn: (r) => ({ _time: now(), _value: float(v: r._value), _field: "Luftdruck" }))
  |> group(columns: ["_field"])
'@
$pPressNow = New-StatPanel -Title 'Luftdruck (aktuell)' `
    -Description 'Aktueller Mittelwert der aktiven Aqara-Sensoren' `
    -GridPos @{ x = 0; y = 64; w = 4; h = 8 } `
    -Unit 'pressurehpa' -Decimals 1 -ColorMode 'value' `
    -ThresholdSteps @(@{ color = '#5794F2'; value = $null }) `
    -Targets @((New-FluxTarget -RefId 'A' -Query $qPressNow))

$qPressTrend = @'
import "array"

anchor = array.from(rows: [{ cur: -1.0, prev: -1.0 }])

nowP = from(bucket: "zigbee2mqtt")
  |> range(start: -90m, stop: now())
  |> filter(fn: (r) => r["_field"] == "pressure")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> mean()
  |> map(fn: (r) => ({ cur: float(v: r._value), prev: -1.0 }))

oldP = from(bucket: "zigbee2mqtt")
  |> range(start: -4h, stop: -150m)
  |> filter(fn: (r) => r["_field"] == "pressure")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> mean()
  |> map(fn: (r) => ({ cur: -1.0, prev: float(v: r._value) }))

union(tables: [anchor, nowP, oldP])
  |> group()
  |> reduce(
    identity: { cur: -1.0, prev: -1.0 },
    fn: (r, accumulator) => ({
      cur: if r.cur > 0.0 then r.cur else accumulator.cur,
      prev: if r.prev > 0.0 then r.prev else accumulator.prev
    })
  )
  |> filter(fn: (r) => r.cur > 0.0 and r.prev > 0.0)
  |> map(fn: (r) => ({ _time: now(), _value: r.cur - r.prev, _field: "Tendenz 3h" }))
  |> group(columns: ["_field"])
'@
$pPressTrend = New-StatPanel -Title 'Luftdruck 3h-Tendenz' `
    -Description 'Luftdruckänderung der letzten 3 Stunden (hPa)' `
    -GridPos @{ x = 4; y = 64; w = 4; h = 8 } `
    -Unit 'pressurehpa' -Decimals 1 -ColorMode 'value' `
    -ThresholdSteps @(
        @{ color = '#FF9830'; value = $null },
        @{ color = '#73BF69'; value = -1.5 },
        @{ color = '#5794F2'; value = 1.5 }
    ) `
    -Targets @((New-FluxTarget -RefId 'A' -Query $qPressTrend))

$aqaraNameFn = New-FluxDeviceNameFn -Items $aqaraSensors
$aqaraColorOverrides = @($aqaraSensors | Sort-Object canonicalName | ForEach-Object {
    New-ColorOverride -Name $_.canonicalName -HexColor $_.color
})
$qPress7d = @"
$aqaraNameFn

from(bucket: "zigbee2mqtt")
  |> range(start: v.timeRangeStart, stop: v.timeRangeStop)
  |> filter(fn: (r) => r["_field"] == "pressure")
  |> filter(fn: (r) =>
$aqTempOrExpr)
  |> aggregateWindow(every: v.windowPeriod, fn: mean, createEmpty: false)
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value), _field: deviceName(id: r.deviceId) }))
  |> group()
  |> sort(columns: ["_field", "_time"])
  |> group(columns: ["_field"])
  |> yield(name: "mean")
"@
$pPress7d = New-TimeseriesPanel -Title 'Luftdruck 7-Tage-Verlauf' `
    -Description '7-Tage-Luftdruckverlauf der Aqara-Sensoren' `
    -GridPos @{ x = 8; y = 64; w = 16; h = 8 } `
    -Targets @((New-FluxTarget -RefId 'A' -Query $qPress7d)) `
    -Unit 'pressurehpa' -TimeFrom '7d' -Overrides $aqaraColorOverrides

$row4 = New-RowPanel -Title 'Türen, Fenster & Wetter' -Y 54 -Collapsed $true `
    -ChildPanels @($pContactTimeline, $pPressNow, $pPressTrend, $pPress7d)

# =========================================================================
# ROW 5: Sensoren & Technik (collapsed: true, Unter-Panels in row.panels)
# =========================================================================
$qShcHealth = @'
from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "deviceHealth")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({
    _time: r._time,
    deviceId: r.deviceId,
    deviceName: r.deviceName,
    deviceModel: r.deviceModel,
    room: r.room,
    _field: r._field,
    _value: string(v: r._value)
  }))
  |> group(columns: ["deviceId", "deviceName", "deviceModel", "room"])
  |> pivot(rowKey: ["deviceId", "deviceName", "deviceModel", "room", "_time"], columnKey: ["_field"], valueColumn: "_value")
  |> group()
  |> map(fn: (r) => ({
    "Gerät": r.deviceName,
    Raum: r.room,
    Modell: r.deviceModel,
    Status: if exists r.statusText then r.statusText else "UNDEFINED",
    "Störungen": if exists r.faultCount then int(v: float(v: r.faultCount)) else 0,
    "Störungsmeldung": if exists r.faultSummary then r.faultSummary else "OK",
    "Alter (Min.)": float(v: uint(v: now()) - uint(v: r._time)) / 60000000000.0
  }))
  |> sort(columns: ["Status", "Gerät"])
'@
$shcHealthOverrides = @(
    (New-FieldOverride -Name 'Status' -Properties @(
        [ordered]@{
            id    = 'custom.cellOptions'
            value = [ordered]@{ type = 'color-background' }
        },
        [ordered]@{
            id    = 'mappings'
            value = @(
                [ordered]@{
                    options = [ordered]@{
                        'AVAILABLE'   = [ordered]@{ color = '#37872D'; index = 0 }
                        'UNDEFINED'   = [ordered]@{ color = '#EAB839'; index = 1 }
                        'UNAVAILABLE' = [ordered]@{ color = '#F2495C'; index = 2 }
                    }
                    type    = 'value'
                }
            )
        }
    )),
    (New-FieldOverride -Name 'Störungen' -Properties @(
        [ordered]@{ id = 'decimals'; value = 0 },
        [ordered]@{
            id    = 'custom.cellOptions'
            value = [ordered]@{ type = 'color-text' }
        },
        [ordered]@{
            id    = 'thresholds'
            value = [ordered]@{
                mode  = 'absolute'
                steps = (New-ThresholdSteps -Steps @(
                    @{ color = '#73BF69'; value = $null },
                    @{ color = '#F2495C'; value = 1 }
                ))
            }
        }
    )),
    (New-FieldOverride -Name 'Alter (Min.)' -Properties @(
        [ordered]@{ id = 'unit'; value = 'm' },
        [ordered]@{ id = 'decimals'; value = 1 }
    ))
)
$pShcHealth = New-TablePanel -Title 'SHC-Gerätegesundheit' `
    -Description 'Alle 25 physischen Bosch-SHC-Geräte (inkl. Springer und Außenkamera 3yes) mit Status und Störungsmeldungen' `
    -GridPos @{ x = 0; y = 56; w = 24; h = 11 } `
    -Targets @((New-FluxTarget -RefId 'A' -Query $qShcHealth)) `
    -Overrides $shcHealthOverrides

$aqDiagAnchorRows = ($aqaraSensors | ForEach-Object {
    "  { deviceId: `"$($_.deviceId)`", _field: `"seed`", _value: 0.0, ageH: 999999.0 }"
}) -join ",`n"
$qAqDiag = @"
import "array"

$aqaraNameFn

anchor = array.from(rows: [
$aqDiagAnchorRows
])

base = from(bucket: "zigbee2mqtt")
  |> range(start: -365d)
  |> filter(fn: (r) => r["_field"] == "battery" or r["_field"] == "voltage" or r["_field"] == "linkquality" or r["_field"] == "poweroutagecount" or r["_field"] == "temp")
  |> filter(fn: (r) =>
$aqTempOrExpr)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({
    deviceId: r.deviceId,
    _field: r._field,
    _value: float(v: r._value),
    ageH: float(v: uint(v: now()) - uint(v: r._time)) / 3600000000000.0
  }))

union(tables: [anchor, base])
  |> group(columns: ["deviceId"])
  |> reduce(
    identity: { bat: -1.0, volt: -1.0, lqi: -1.0, restarts: -1.0, temp: -999.0, ageH: 999999.0 },
    fn: (r, accumulator) => ({
      bat: if r._field == "battery" then r._value else accumulator.bat,
      volt: if r._field == "voltage" then r._value else accumulator.volt,
      lqi: if r._field == "linkquality" then r._value else accumulator.lqi,
      restarts: if r._field == "poweroutagecount" then r._value else accumulator.restarts,
      temp: if r._field == "temp" then r._value else accumulator.temp,
      ageH: if r.ageH < accumulator.ageH then r.ageH else accumulator.ageH
    })
  )
  |> group()
  |> map(fn: (r) => ({
    Sensor: deviceName(id: r.deviceId),
    "Batterie %": r.bat,
    "Spannung mV": r.volt,
    LQI: r.lqi,
    Neustarts: r.restarts,
    "Letzter Wert °C": r.temp,
    "Letzte Meldung (Alter in Std.)": r.ageH
  }))
  |> sort(columns: ["Sensor"])
"@
$aqDiagMissingMap = @(
    [ordered]@{
        options = [ordered]@{
            '-1' = [ordered]@{ color = '#6E7681'; index = 0; text = '–' }
        }
        type    = 'value'
    }
)
$aqDiagOverrides = @(
    (New-FieldOverride -Name 'Batterie %' -Properties @(
        [ordered]@{ id = 'unit'; value = 'percent' },
        [ordered]@{ id = 'decimals'; value = 0 },
        [ordered]@{ id = 'mappings'; value = $aqDiagMissingMap },
        [ordered]@{
            id    = 'custom.cellOptions'
            value = [ordered]@{ type = 'color-text' }
        },
        [ordered]@{
            id    = 'thresholds'
            value = [ordered]@{
                mode  = 'absolute'
                steps = @(New-ThresholdSteps -Steps @(
                    @{ color = '#6E7681'; value = $null },
                    @{ color = '#F2495C'; value = 0 },
                    @{ color = '#EAB839'; value = 25 },
                    @{ color = '#73BF69'; value = 50 }
                ))
            }
        }
    )),
    (New-FieldOverride -Name 'Spannung mV' -Properties @(
        [ordered]@{ id = 'unit'; value = 'mvolt' },
        [ordered]@{ id = 'decimals'; value = 0 },
        [ordered]@{ id = 'mappings'; value = $aqDiagMissingMap }
    )),
    (New-FieldOverride -Name 'LQI' -Properties @(
        [ordered]@{ id = 'decimals'; value = 0 },
        [ordered]@{ id = 'mappings'; value = $aqDiagMissingMap }
    )),
    (New-FieldOverride -Name 'Neustarts' -Properties @(
        [ordered]@{ id = 'decimals'; value = 0 },
        [ordered]@{ id = 'mappings'; value = $aqDiagMissingMap }
    )),
    (New-FieldOverride -Name 'Letzter Wert °C' -Properties @(
        [ordered]@{ id = 'unit'; value = 'celsius' },
        [ordered]@{ id = 'decimals'; value = 2 },
        [ordered]@{
            id    = 'mappings'
            value = @(
                [ordered]@{
                    options = [ordered]@{
                        '-999' = [ordered]@{ color = '#6E7681'; index = 0; text = '–' }
                    }
                    type    = 'value'
                }
            )
        }
    )),
    (New-FieldOverride -Name 'Letzte Meldung (Alter in Std.)' -Properties @(
        [ordered]@{ id = 'unit'; value = 'h' },
        [ordered]@{ id = 'decimals'; value = 1 },
        [ordered]@{
            id    = 'mappings'
            value = @(
                [ordered]@{
                    options = [ordered]@{
                        from   = 99999
                        to     = 1000000000
                        result = [ordered]@{ color = '#F2495C'; index = 0; text = '> 365 d' }
                    }
                    type    = 'range'
                }
            )
        },
        [ordered]@{
            id    = 'custom.cellOptions'
            value = [ordered]@{ type = 'color-background' }
        },
        [ordered]@{
            id    = 'thresholds'
            value = [ordered]@{
                mode  = 'absolute'
                steps = @(New-ThresholdSteps -Steps @(
                    @{ color = '#37872D'; value = $null },
                    @{ color = '#EAB839'; value = 6 },
                    @{ color = '#F2495C'; value = 24 }
                ))
            }
        }
    ))
)
$pAqDiag = New-TablePanel -Title 'Aqara-Diagnose' `
    -Description 'Letzte Meldung, Batteriestand, Spannung, LQI und Neustarts je Aqara-Sensor (inkl. Langzeit-Stummschaltung > 24 h)' `
    -GridPos @{ x = 0; y = 67; w = 24; h = 8 } `
    -Targets @((New-FluxTarget -RefId 'A' -Query $qAqDiag)) `
    -Overrides $aqDiagOverrides

function New-AqaraDiagTimeseries {
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][string]$FieldName,
        [Parameter(Mandatory)][string]$Unit,
        [Parameter(Mandatory)][hashtable]$GridPos,
        [string]$LegendDisplayMode = 'table'
    )
    $q = @"
$aqaraNameFn

from(bucket: "zigbee2mqtt")
  |> range(start: v.timeRangeStart, stop: v.timeRangeStop)
  |> filter(fn: (r) => r["_field"] == "$FieldName")
  |> filter(fn: (r) =>
$aqTempOrExpr)
  |> aggregateWindow(every: v.windowPeriod, fn: mean, createEmpty: false)
  |> map(fn: (r) => ({ _time: r._time, _value: float(v: r._value), _field: deviceName(id: r.deviceId) }))
  |> group()
  |> sort(columns: ["_field", "_time"])
  |> group(columns: ["_field"])
  |> yield(name: "mean")
"@
    return New-TimeseriesPanel -Title $Title -GridPos $GridPos `
        -Targets @((New-FluxTarget -RefId 'A' -Query $q)) `
        -Unit $Unit -TimeFrom '14d' -LegendDisplayMode $LegendDisplayMode -Overrides $aqaraColorOverrides
}

$pAqVolt = New-AqaraDiagTimeseries -Title 'Aqara Batteriespannung' -FieldName 'voltage' -Unit 'mvolt' `
    -GridPos @{ x = 0; y = 75; w = 8; h = 10 }
$pAqBat = New-AqaraDiagTimeseries -Title 'Aqara Batterie in %' -FieldName 'battery' -Unit 'percent' `
    -GridPos @{ x = 8; y = 75; w = 8; h = 10 }
$pAqLqi = New-AqaraDiagTimeseries -Title 'Aqara Funkqualität (LQI)' -FieldName 'linkquality' -Unit 'none' `
    -GridPos @{ x = 16; y = 75; w = 8; h = 10 }

$row5 = New-RowPanel -Title 'Sensoren & Technik' -Y 55 -Collapsed $true `
    -ChildPanels @($pShcHealth, $pAqDiag, $pAqVolt, $pAqBat, $pAqLqi)

# =========================================================================
# Mobil-Ansicht (Fairphone 4, ~393 px Hochformat, einspaltig w = 24)
# =========================================================================
$dashboardLinks = @(
    [ordered]@{
        asDropdown  = $false
        icon        = 'external link'
        includeVars = $false
        keepTime    = $true
        tags        = @()
        targetBlank = $false
        title       = 'Mobilansicht (Fairphone)'
        tooltip     = 'Zur optimierten Smartphone-Ansicht wechseln'
        type        = 'link'
        url         = '/grafana/d/jaylab-haus-zentrale-mobil/jaylab-haus-zentrale-mobil'
    }
)
$dashboardTitle = 'Jaylab Haus-Zentrale'
$dashboardUid = 'jaylab-haus-zentrale'
$dashboardTags = @('smart-home', 'jaylab')
$dashboardPanels = @(
    $row1,
    $pWashStatus,
    $pWashDetails,
    $pWashCurve,
    $pCreality,
    $pCrealityDetails,
    $pOtherPlugs,
    $pDoorsStat,
    $pAlarm,
    $pHealthStat,
    $row2,
    $pMatrix,
    $pTempHistory,
    $pValveHistory,
    $pHumHistory,
    $row3,
    $row4,
    $row5
)
$payloadMessage = 'Deterministisches Dashboard Jaylab Haus-Zentrale (5 Rows, kanonische Etagen-/Gerätenamen inkl. Springer, feste Farben, A-Z-Legenden)'

if ($Variant -eq 'Mobile') {
    $script:NextPanelId = 1

    # Row 1: Auf einen Blick (offen, einspaltig w=24)
    $mRow1 = New-RowPanel -Title 'Auf einen Blick' -Y 0 -Collapsed $false

    $mWashPair = New-WasherStatusPanels -Plug $plugWasch
    $mWashStatus = $mWashPair[0]
    $mWashStatus.gridPos = @{ x = 0; y = 1; w = 24; h = 3 }
    $mWashStatus.options.text.valueSize = 32

    $mWashDetails = $mWashPair[1]
    $mWashDetails.gridPos = @{ x = 0; y = 4; w = 24; h = 5 }
    $mWashDetails.options.text.titleSize = 12
    $mWashDetails.options.text.valueSize = 14

    $mWashCurve = New-TimeseriesPanel -Title 'Waschmaschine — 6h Leistung' `
        -Description "Leistungsaufnahme der letzten 6 Stunden inkl. Schwellenwerte ($washStopW W / $washStartW W)" `
        -GridPos @{ x = 0; y = 9; w = 24; h = 5 } `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qWash6h)) `
        -Unit 'watt' -Min 0 -TimeFrom '6h' -LegendDisplayMode 'list' `
        -ThresholdStyleMode 'dashed' `
        -ThresholdSteps @(
            @{ color = 'green'; value = $null },
            @{ color = 'yellow'; value = $washStopW },
            @{ color = 'orange'; value = $washStartW }
        ) `
        -Overrides @((New-ColorOverride -Name $plugWasch.canonicalName -HexColor $plugWasch.color))

    $qDoorsMobileTable = @"
import "array"
$contactBaseFlux

rStatus = $contactReduceBody
  |> map(fn: (r) => ({
    ord: 1,
    Bereich: "Status",
    Wert: string(v: r.openCnt) + " offen (" + string(v: r.availCnt) + " err.)"
  }))

rOpen = $contactReduceBody
  |> map(fn: (r) => ({
    ord: 2,
    Bereich: "Offen",
    Wert: if r.openCnt > 0 then r.openNames else "Keine"
  }))

rUnavail = $contactReduceBody
  |> map(fn: (r) => ({
    ord: 3,
    Bereich: "Nicht erreichbar",
    Wert: if r.unavailCnt > 0 then string(v: r.unavailCnt) + ": " + r.unavailNames else "0"
  }))

union(tables: [rStatus, rOpen, rUnavail])
  |> group()
  |> sort(columns: ["ord"])
  |> keep(columns: ["Bereich", "Wert"])
"@
    $mDoorsOverrides = @(
        (New-FieldOverride -Name 'Bereich' -Properties @(
            [ordered]@{ id = 'custom.align'; value = 'left' },
            [ordered]@{ id = 'custom.width'; value = 125 }
        )),
        (New-FieldOverride -Name 'Wert' -Properties @(
            [ordered]@{ id = 'custom.align'; value = 'left' },
            [ordered]@{ id = 'custom.wrapText'; value = $true },
            [ordered]@{
                id    = 'custom.cellOptions'
                value = [ordered]@{ mode = 'basic'; type = 'color-background' }
            },
            [ordered]@{
                id    = 'mappings'
                value = @(
                    [ordered]@{
                        options = [ordered]@{
                            'Keine' = [ordered]@{ color = '#37872D'; index = 0 }
                            '0'     = [ordered]@{ color = '#37872D'; index = 1 }
                        }
                        type    = 'value'
                    },
                    [ordered]@{
                        options = [ordered]@{
                            pattern = '^0 offen.*'
                            result  = [ordered]@{ color = '#37872D'; index = 2 }
                        }
                        type    = 'regex'
                    },
                    [ordered]@{
                        options = [ordered]@{
                            pattern = '^[1-9][0-9]* offen.*'
                            result  = [ordered]@{ color = '#F2495C'; index = 3 }
                        }
                        type    = 'regex'
                    },
                    [ordered]@{
                        options = [ordered]@{
                            pattern = '^[1-9][0-9]*: .*'
                            result  = [ordered]@{ color = '#EAB839'; index = 4 }
                        }
                        type    = 'regex'
                    },
                    [ordered]@{
                        options = [ordered]@{
                            pattern = '^.+$'
                            result  = [ordered]@{ color = '#F2495C'; index = 5 }
                        }
                        type    = 'regex'
                    }
                )
            }
        ))
    )
    $mDoors = New-TablePanel -Title 'Fenster & Türen' `
        -Description 'Offene und nicht erreichbare Kontakte aus contactStatus (alle 9 Kontakte)' `
        -GridPos @{ x = 0; y = 14; w = 24; h = 4 } `
        -CellHeight 'md' -ShowHeader $false `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qDoorsMobileTable)) `
        -Overrides $mDoorsOverrides

    $mAlarm = New-TablePanel -Title 'Alarmsystem & Anwesenheit' `
        -Description 'Zustand von Alarmsystem, Sirene und Anwesenheitssimulation' `
        -GridPos @{ x = 0; y = 18; w = 24; h = 4 } `
        -CellHeight 'md' -ShowHeader $false `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qAlarmTable)) `
        -Overrides $alarmOverrides

    $mHealth = New-TablePanel -Title 'Auffällige Geräte' `
        -Description 'Summe nicht erreichbarer/gestörter SHC-Geräte und überfälliger/batterieschwacher Aqara-Sensoren' `
        -GridPos @{ x = 0; y = 22; w = 24; h = 4 } `
        -CellHeight 'md' -ShowHeader $false `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qHealthTable)) `
        -Overrides $healthOverrides

    $otherMobilePlugs = @($plugCreality) + @($otherPlugs)
    $otherMobIdx = 1
    $otherMobRows = ($otherMobilePlugs | ForEach-Object {
        $row = "  { deviceId: `"$($_.deviceId)`", ord: $otherMobIdx, name: `"$($_.canonicalName)`", available: -1.0, switchOn: -1.0, power: -1.0, stateCode: -1.0 }"
        $otherMobIdx++
        $row
    }) -join ",`n"
    $otherMobFilter = New-FluxDeviceIdOrExpr -DeviceIds @($otherMobilePlugs | ForEach-Object { $_.deviceId })
    $crealityId = $plugCreality.deviceId
    $crealityRun = $plugCreality.applianceConfig.runningLabel
    $qOtherMobileTable = @"
import "array"
import "math"

anchor = array.from(rows: [
$otherMobRows
])

dh = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "deviceHealth" and r["_field"] == "available")
  |> filter(fn: (r) =>
$otherMobFilter)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({ deviceId: r.deviceId, ord: 99, name: "", available: float(v: r._value), switchOn: -1.0, power: -1.0, stateCode: -1.0 }))

pmSwitch = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "powerMeter" and r["_field"] == "switchOn")
  |> filter(fn: (r) =>
$otherMobFilter)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({ deviceId: r.deviceId, ord: 99, name: "", available: -1.0, switchOn: float(v: r._value), power: -1.0, stateCode: -1.0 }))

pmPower = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "powerMeter" and r["_field"] == "power")
  |> filter(fn: (r) =>
$otherMobFilter)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({ deviceId: r.deviceId, ord: 99, name: "", available: -1.0, switchOn: -1.0, power: float(v: r._value), stateCode: -1.0 }))

appState = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "stateCode" and r["deviceId"] == "$crealityId")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({ deviceId: r.deviceId, ord: 99, name: "", available: -1.0, switchOn: -1.0, power: -1.0, stateCode: float(v: r._value) }))

union(tables: [anchor, dh, pmSwitch, pmPower, appState])
  |> group(columns: ["deviceId"])
  |> reduce(
    identity: { ord: 99, name: "", available: -1.0, switchOn: -1.0, power: -1.0, stateCode: -1.0 },
    fn: (r, accumulator) => ({
      ord: if r.ord < accumulator.ord then r.ord else accumulator.ord,
      name: if r.name != "" then r.name else accumulator.name,
      available: if r.available >= 0.0 then r.available else accumulator.available,
      switchOn: if r.switchOn >= 0.0 then r.switchOn else accumulator.switchOn,
      power: if r.power >= 0.0 then r.power else accumulator.power,
      stateCode: if r.stateCode >= 0.0 then r.stateCode else accumulator.stateCode
    })
  )
  |> group()
  |> sort(columns: ["ord"])
  |> map(fn: (r) => ({
    Gerät: r.name,
    Zustand:
      if r.available == 0.0 then "Nicht erreichbar"
      else if r.stateCode == 2.0 and r.power >= 0.0 then "$crealityRun (" + string(v: math.round(x: r.power * 10.0) / 10.0) + " W)"
      else if r.stateCode == 2.0 then "$crealityRun"
      else if r.stateCode == 3.0 then "Fertig"
      else if r.switchOn == 0.0 then "Aus"
      else if r.switchOn == 1.0 and r.power >= 0.0 then "Ein (" + string(v: math.round(x: r.power * 10.0) / 10.0) + " W)"
      else if r.switchOn == 1.0 then "Ein"
      else "–"
  }))
  |> keep(columns: ["Gerät", "Zustand"])
"@
    $mOtherPlugsOverrides = @(
        (New-FieldOverride -Name 'Gerät' -Properties @(
            [ordered]@{ id = 'custom.align'; value = 'left' },
            [ordered]@{ id = 'custom.width'; value = 145 }
        )),
        (New-FieldOverride -Name 'Zustand' -Properties @(
            [ordered]@{ id = 'custom.align'; value = 'center' },
            [ordered]@{
                id    = 'custom.cellOptions'
                value = [ordered]@{ mode = 'basic'; type = 'color-background' }
            },
            [ordered]@{
                id    = 'mappings'
                value = @(
                    [ordered]@{
                        options = [ordered]@{
                            'Aus'              = [ordered]@{ color = '#6E7681'; index = 0 }
                            'Bereit'           = [ordered]@{ color = '#3274D9'; index = 1 }
                            'Fertig'           = [ordered]@{ color = '#37872D'; index = 2 }
                            'Nicht erreichbar' = [ordered]@{ color = '#EAB839'; index = 3 }
                        }
                        type    = 'value'
                    },
                    [ordered]@{
                        options = [ordered]@{
                            pattern = "^$crealityRun.*"
                            result  = [ordered]@{ color = '#FF9830'; index = 4 }
                        }
                        type    = 'regex'
                    },
                    [ordered]@{
                        options = [ordered]@{
                            pattern = '^Ein.*'
                            result  = [ordered]@{ color = '#37872D'; index = 5 }
                        }
                        type    = 'regex'
                    }
                )
            }
        ))
    )
    $mOtherPlugs = New-TablePanel -Title 'Weitere Verbraucher' `
        -Description 'Kompakter Schalt- und Betriebszustand für Creality, ZS Kompressor und Springer' `
        -GridPos @{ x = 0; y = 26; w = 24; h = 4 } `
        -CellHeight 'md' -ShowHeader $false `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qOtherMobileTable)) `
        -Overrides $mOtherPlugsOverrides

    # Row 2: Räume & Klima (offen, kompakte 4-Spalten-Übersicht ohne horizontales Scrollen)
    $mRow2 = New-RowPanel -Title 'Räume & Klima' -Y 30 -Collapsed $false
    $mMatrixMainTrans = @(
        [ordered]@{
            id      = 'joinByField'
            options = [ordered]@{ byField = 'Raum'; mode = 'outer' }
        },
        [ordered]@{
            id      = 'sortBy'
            options = [ordered]@{
                fields = [ordered]@{}
                sort   = @([ordered]@{ desc = $false; field = 'Sortierung' })
            }
        },
        [ordered]@{
            id      = 'organize'
            options = [ordered]@{
                excludeByName = [ordered]@{ Sortierung = $true }
                indexByName   = [ordered]@{
                    Raum      = 0
                    'Ist °C'  = 1
                    'Soll °C' = 2
                    Fenster   = 3
                }
                renameByName  = [ordered]@{}
            }
        }
    )
    $mMatrixMainOverrides = @(
        (New-FieldOverride -Name 'Raum' -Properties @(
            [ordered]@{ id = 'custom.width'; value = 165 }
        )),
        (New-FieldOverride -Name 'Ist °C' -Properties @(
            [ordered]@{ id = 'unit'; value = 'celsius' },
            [ordered]@{ id = 'decimals'; value = 1 },
            [ordered]@{ id = 'custom.width'; value = 65 }
        )),
        (New-FieldOverride -Name 'Soll °C' -Properties @(
            [ordered]@{ id = 'unit'; value = 'celsius' },
            [ordered]@{ id = 'decimals'; value = 1 },
            [ordered]@{ id = 'custom.width'; value = 65 }
        )),
        (New-FieldOverride -Name 'Fenster' -Properties @(
            [ordered]@{ id = 'custom.width'; value = 85 },
            [ordered]@{
                id    = 'custom.cellOptions'
                value = [ordered]@{ type = 'color-background' }
            },
            [ordered]@{
                id    = 'mappings'
                value = @(
                    [ordered]@{
                        options = [ordered]@{
                            'CLOSED'      = [ordered]@{ color = '#37872D'; index = 0; text = 'Zu' }
                            'OPEN'        = [ordered]@{ color = '#F2495C'; index = 1; text = 'Offen' }
                            'UNAVAILABLE' = [ordered]@{ color = '#EAB839'; index = 2; text = 'N. err.' }
                        }
                        type    = 'value'
                    }
                )
            }
        ))
    )
    $mMatrixMain = New-TablePanel -Title 'Raum-Übersicht (11 Klimaräume)' `
        -Description 'Kompakte 4-Spalten-Übersicht für das Smartphone (ohne horizontales Scrollen)' `
        -GridPos @{ x = 0; y = 31; w = 24; h = 11 } `
        -Targets @(
            (New-FluxTarget -RefId 'A' -Query $qMatrixRooms),
            (New-FluxTarget -RefId 'B' -Query $qMatrixIst),
            (New-FluxTarget -RefId 'C' -Query $qMatrixSoll),
            (New-FluxTarget -RefId 'D' -Query $qMatrixWindow)
        ) `
        -Transformations $mMatrixMainTrans -Overrides $mMatrixMainOverrides

    # Row 3: Heizungsdetails & Verläufe (eingeklappt)
    $mMatrixDetailsTrans = @(
        [ordered]@{
            id      = 'joinByField'
            options = [ordered]@{ byField = 'Raum'; mode = 'outer' }
        },
        [ordered]@{
            id      = 'calculateField'
            options = [ordered]@{
                alias         = 'Diff °C'
                binary        = [ordered]@{ left = 'Ist °C'; operator = '-'; right = 'Soll °C' }
                mode          = 'binary'
                replaceFields = $false
            }
        },
        [ordered]@{
            id      = 'sortBy'
            options = [ordered]@{
                fields = [ordered]@{}
                sort   = @([ordered]@{ desc = $false; field = 'Sortierung' })
            }
        },
        [ordered]@{
            id      = 'organize'
            options = [ordered]@{
                excludeByName = [ordered]@{
                    Sortierung = $true
                    'Ist °C'   = $true
                    'Soll °C'  = $true
                }
                indexByName   = [ordered]@{
                    Raum        = 0
                    'Diff °C'   = 1
                    'Ventil %'  = 2
                    'Feuchte %' = 3
                    Heizbedarf  = 4
                }
                renameByName  = [ordered]@{}
            }
        }
    )
    $mMatrixDetails = New-TablePanel -Title 'Heizungsdetails (11 Räume)' `
        -Description 'Regelabweichung, Ventilöffnung, Luftfeuchtigkeit und Heizbedarf je Raum' `
        -GridPos @{ x = 0; y = 43; w = 24; h = 11 } `
        -Targets @(
            (New-FluxTarget -RefId 'A' -Query $qMatrixRooms),
            (New-FluxTarget -RefId 'B' -Query $qMatrixIst),
            (New-FluxTarget -RefId 'C' -Query $qMatrixSoll),
            (New-FluxTarget -RefId 'D' -Query $qMatrixValve),
            (New-FluxTarget -RefId 'E' -Query $qMatrixDemand),
            (New-FluxTarget -RefId 'F' -Query $qMatrixHumidity)
        ) `
        -Transformations $mMatrixDetailsTrans -Overrides $matrixOverrides

    $mTempHistory = New-TimeseriesPanel -Title 'Temperatur-Verlauf' `
        -Description 'Alle 17 Temperaturfühler mit kanonischen Etagen-/Gerätenamen' `
        -GridPos @{ x = 0; y = 54; w = 24; h = 8 } `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qTempHistory)) `
        -Unit 'celsius' -LegendDisplayMode 'list' -Overrides $tempOverrides

    $mValveHistory = New-TimeseriesPanel -Title 'Ventilstellung' `
        -Description 'Ventilöffnung aller 10 Heizkörperthermostate (0–100 %)' `
        -GridPos @{ x = 0; y = 62; w = 24; h = 8 } `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qValveHistory)) `
        -Unit 'percent' -Min 0 -Max 100 -LegendDisplayMode 'list' -Overrides $valveOverrides

    $mHumHistory = New-TimeseriesPanel -Title 'Luftfeuchtigkeit' `
        -Description 'Alle 7 Feuchtesensoren inkl. hinterlegter Komfortzone 40–60 %' `
        -GridPos @{ x = 0; y = 70; w = 24; h = 8 } `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qHumHistory)) `
        -Unit 'humidity' -Min 0 -Max 100 -LegendDisplayMode 'list' `
        -ThresholdStyleMode 'area' `
        -ThresholdSteps @(
            @{ color = 'orange'; value = $null },
            @{ color = 'green'; value = 40 },
            @{ color = 'orange'; value = 60 },
            @{ color = 'red'; value = 70 }
        ) `
        -Overrides $humOverrides

    $mRow3 = New-RowPanel -Title 'Heizungsdetails & Verläufe' -Y 42 -Collapsed $true `
        -ChildPanels @($mMatrixDetails, $mTempHistory, $mValveHistory, $mHumHistory)

    # Row 4: Energie & Verbraucher (eingeklappt)
    $mPlugPowerTs = New-TimeseriesPanel -Title 'Leistungsverlauf (W)' `
        -Description 'Momentane Leistungsaufnahme aller 4 Smart-Steckdosen' `
        -GridPos @{ x = 0; y = 44; w = 24; h = 7 } `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qPlugPowerTs)) `
        -Unit 'watt' -Min 0 -LegendDisplayMode 'list' -Overrides $plugColorOverrides

    $mPlugEnergyTs = New-TimeseriesPanel -Title 'Energieverbrauch je Zeitraum (kWh)' `
        -Description 'Stündlicher Energieverbrauch aus Zählerdifferenz' `
        -GridPos @{ x = 0; y = 51; w = 24; h = 7 } `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qPlugEnergyTs)) `
        -Unit 'kwatth' -Min 0 -DrawStyle 'bars' -FillOpacity 65 -LegendDisplayMode 'list' `
        -LegendCalcs @('sum', 'lastNotNull', 'max') -Overrides $plugColorOverrides

    $mPlugTable = New-TablePanel -Title 'Verbraucher-Übersicht' `
        -Description 'Schaltzustand, aktuelle Leistung, letzter Wasch-/Druckzyklus und Gesamtzählerstand' `
        -GridPos @{ x = 0; y = 58; w = 24; h = 5 } `
        -Targets @(
            (New-FluxTarget -RefId 'A' -Query $qPlugTableSeed),
            (New-FluxTarget -RefId 'B' -Query $qPlugTableSwitch),
            (New-FluxTarget -RefId 'C' -Query $qPlugTablePower),
            (New-FluxTarget -RefId 'D' -Query $qPlugTableState),
            (New-FluxTarget -RefId 'E' -Query $qPlugTableCycleKwh),
            (New-FluxTarget -RefId 'F' -Query $qPlugTableCycleMin),
            (New-FluxTarget -RefId 'G' -Query $qPlugTableTotalKwh)
        ) `
        -Transformations $plugTableTransformations -Overrides $plugTableOverrides

    $mRow4 = New-RowPanel -Title 'Energie & Verbraucher' -Y 43 -Collapsed $true `
        -ChildPanels @($mPlugPowerTs, $mPlugEnergyTs, $mPlugTable)

    # Row 5: Türen, Fenster & Wetter (eingeklappt)
    $mContactTimeline = [ordered]@{
        datasource  = $pContactTimeline.datasource
        description = $pContactTimeline.description
        fieldConfig = $pContactTimeline.fieldConfig
        gridPos     = @{ x = 0; y = 45; w = 24; h = 8 }
        id          = (Get-NextPanelId)
        options     = $pContactTimeline.options
        targets     = $pContactTimeline.targets
        title       = $pContactTimeline.title
        transformations = @()
        type        = 'state-timeline'
    }
    $mPressNow = New-StatPanel -Title 'Luftdruck (aktuell)' `
        -Description 'Aktueller Mittelwert der aktiven Aqara-Sensoren' `
        -GridPos @{ x = 0; y = 53; w = 24; h = 3 } `
        -Unit 'pressurehpa' -Decimals 1 -ColorMode 'value' `
        -ThresholdSteps @(@{ color = '#5794F2'; value = $null }) `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qPressNow))
    $mPressTrend = New-StatPanel -Title 'Luftdruck 3h-Tendenz' `
        -Description 'Luftdruckänderung der letzten 3 Stunden (hPa)' `
        -GridPos @{ x = 0; y = 56; w = 24; h = 3 } `
        -Unit 'pressurehpa' -Decimals 1 -ColorMode 'value' `
        -ThresholdSteps @(
            @{ color = '#FF9830'; value = $null },
            @{ color = '#73BF69'; value = -1.5 },
            @{ color = '#5794F2'; value = 1.5 }
        ) `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qPressTrend))
    $mPress7d = New-TimeseriesPanel -Title 'Luftdruck 7-Tage-Verlauf' `
        -Description '7-Tage-Luftdruckverlauf der Aqara-Sensoren' `
        -GridPos @{ x = 0; y = 59; w = 24; h = 7 } `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qPress7d)) `
        -Unit 'pressurehpa' -TimeFrom '7d' -LegendDisplayMode 'list' -Overrides $aqaraColorOverrides

    $mRow5 = New-RowPanel -Title 'Türen, Fenster & Wetter' -Y 44 -Collapsed $true `
        -ChildPanels @($mContactTimeline, $mPressNow, $mPressTrend, $mPress7d)

    # Row 6: Sensoren & Technik (eingeklappt)
    $mShcHealth = New-TablePanel -Title 'SHC-Gerätegesundheit' `
        -Description $pShcHealth.description `
        -GridPos @{ x = 0; y = 46; w = 24; h = 10 } `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qShcHealth)) `
        -Overrides $shcHealthOverrides
    $mAqDiag = New-TablePanel -Title 'Aqara-Diagnose' `
        -Description $pAqDiag.description `
        -GridPos @{ x = 0; y = 56; w = 24; h = 7 } `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qAqDiag)) `
        -Overrides $aqDiagOverrides
    $mAqVolt = New-AqaraDiagTimeseries -Title 'Aqara Batteriespannung' -FieldName 'voltage' -Unit 'mvolt' `
        -GridPos @{ x = 0; y = 63; w = 24; h = 7 } -LegendDisplayMode 'list'
    $mAqBat = New-AqaraDiagTimeseries -Title 'Aqara Batterie in %' -FieldName 'battery' -Unit 'percent' `
        -GridPos @{ x = 0; y = 70; w = 24; h = 7 } -LegendDisplayMode 'list'
    $mAqLqi = New-AqaraDiagTimeseries -Title 'Aqara Funkqualität (LQI)' -FieldName 'linkquality' -Unit 'none' `
        -GridPos @{ x = 0; y = 77; w = 24; h = 7 } -LegendDisplayMode 'list'

    $mRow6 = New-RowPanel -Title 'Sensoren & Technik' -Y 45 -Collapsed $true `
        -ChildPanels @($mShcHealth, $mAqDiag, $mAqVolt, $mAqBat, $mAqLqi)

    $dashboardLinks = @(
        [ordered]@{
            asDropdown  = $false
            icon        = 'external link'
            includeVars = $false
            keepTime    = $true
            tags        = @()
            targetBlank = $false
            title       = 'Desktop-Ansicht'
            tooltip     = 'Zur vollständigen Desktop-Ansicht wechseln'
            type        = 'link'
            url         = '/grafana/d/jaylab-haus-zentrale/jaylab-haus-zentrale'
        }
    )
    $dashboardTitle = 'Jaylab Haus-Zentrale (Mobil)'
    $dashboardUid = 'jaylab-haus-zentrale-mobil'
    $dashboardTags = @('smart-home', 'jaylab', 'mobile')
    $dashboardPanels = @(
        $mRow1,
        $mWashStatus,
        $mWashDetails,
        $mWashCurve,
        $mDoors,
        $mAlarm,
        $mHealth,
        $mOtherPlugs,
        $mRow2,
        $mMatrixMain,
        $mRow3,
        $mRow4,
        $mRow5,
        $mRow6
    )
    $payloadMessage = 'Deterministisches Mobil-Dashboard Jaylab Haus-Zentrale (Fairphone 4, 6 Rows, einspaltig)'
} elseif ($Variant -eq 'Draft') {
    $script:NextPanelId = 1

    # Row 1: Auf einen Blick (offen, überarbeiteter Entwurf für Waschmaschine & alle 4 Steckdosen)
    $dRow1 = New-RowPanel -Title 'Auf einen Blick' -Y 0 -Collapsed $false

    $dWashPair = New-WasherStatusPanels -Plug $plugWasch `
        -StatusGridPos @{ x = 0; y = 1; w = 4; h = 4 } -StatusValueSize 36
    $dWashStatus = $dWashPair[0]

    $qWashDetailsTable = @"
import "array"
import "math"

anchor = array.from(rows: [
  { ord: 1, Kennzahl: "Leistung", Wert: "–" },
  { ord: 2, Kennzahl: "Zyklus", Wert: "–" },
  { ord: 3, Kennzahl: "Dauer", Wert: "–" },
  { ord: 4, Kennzahl: "Letztes Ende", Wert: "–" }
])

rPower = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "powerMeter" and r["_field"] == "power" and r["deviceId"] == "$washDevId")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({ ord: 1, Kennzahl: "Leistung", Wert: string(v: math.round(x: float(v: r._value) * 10.0) / 10.0) + " W" }))

rKwh = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "cycleEnergyWh" and r["deviceId"] == "$washDevId")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({ ord: 2, Kennzahl: "Zyklus", Wert: string(v: math.round(x: float(v: r._value)) / 1000.0) + " kWh" }))

rMin = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "cycleDurationMin" and r["deviceId"] == "$washDevId")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({ ord: 3, Kennzahl: "Dauer", Wert: string(v: int(v: math.round(x: float(v: r._value)))) + " min" }))

rFin = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "finishedAtEpoch" and r["deviceId"] == "$washDevId")
  |> filter(fn: (r) => float(v: r._value) > 0.0)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => {
    ageMin = math.round(x: (float(v: uint(v: now()) / uint(v: 1000000000)) - float(v: r._value)) / 60.0)
    txt = if ageMin < 1.0 then "gerade eben"
      else if ageMin < 60.0 then "vor " + string(v: int(v: ageMin)) + " Min."
      else "vor " + string(v: math.round(x: (ageMin / 60.0) * 10.0) / 10.0) + " Std."
    return { ord: 4, Kennzahl: "Letztes Ende", Wert: txt }
  })

union(tables: [anchor, rPower, rKwh, rMin, rFin])
  |> group(columns: ["ord", "Kennzahl"])
  |> reduce(
    identity: { Wert: "–" },
    fn: (r, accumulator) => ({ Wert: if r.Wert != "–" then r.Wert else accumulator.Wert })
  )
  |> group()
  |> sort(columns: ["ord"])
  |> keep(columns: ["Kennzahl", "Wert"])
"@
    $dWashDetailsOverrides = @(
        (New-FieldOverride -Name 'Kennzahl' -Properties @(
            [ordered]@{ id = 'custom.align'; value = 'left' },
            [ordered]@{ id = 'custom.width'; value = 130 }
        )),
        (New-FieldOverride -Name 'Wert' -Properties @(
            [ordered]@{ id = 'custom.align'; value = 'right' }
        ))
    )
    $dWashDetails = New-TablePanel -Title 'Waschmaschine — Meßdaten' `
        -Description 'Aktuelle Leistung, Zyklusenergie, Laufzeit und letztes Programmende als übersichtliche Tabelle' `
        -GridPos @{ x = 4; y = 1; w = 8; h = 4 } `
        -CellHeight 'md' -ShowHeader $false `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qWashDetailsTable)) `
        -Overrides $dWashDetailsOverrides

    $dWashCurve = New-TimeseriesPanel -Title 'Waschmaschine — 6h Leistung' `
        -Description $pWashCurve.description `
        -GridPos @{ x = 0; y = 5; w = 12; h = 6 } `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qWash6h)) `
        -Unit 'watt' -Min 0 -TimeFrom '6h' `
        -ThresholdStyleMode 'dashed' `
        -ThresholdSteps @(
            @{ color = 'green'; value = $null },
            @{ color = 'yellow'; value = $washStopW },
            @{ color = 'orange'; value = $washStartW }
        ) `
        -Overrides @((New-ColorOverride -Name $plugWasch.canonicalName -HexColor $plugWasch.color))

    $dDoorsStat = New-StatPanel -Title 'Fenster & Türen' `
        -Description $pDoorsStat.description `
        -GridPos @{ x = 12; y = 1; w = 12; h = 5 } `
        -Orientation 'vertical' -JustifyMode 'auto' -WideLayout $true -TitleSize 18 -ValueSize 22 -ReduceFields '/.*/' `
        -Targets @(
            (New-FluxTarget -RefId 'A' -Query $qDoorsSummary),
            (New-FluxTarget -RefId 'B' -Query $qDoorsOpen),
            (New-FluxTarget -RefId 'C' -Query $qDoorsUnavail)
        ) -Overrides $doorsOverrides

    $dAlarm = New-TablePanel -Title 'Alarmsystem & Anwesenheit' `
        -Description $pAlarm.description `
        -GridPos @{ x = 12; y = 6; w = 6; h = 5 } `
        -CellHeight 'lg' -ShowHeader $false `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qAlarmTable)) `
        -Overrides $alarmOverrides

    $dHealthStat = New-TablePanel -Title 'Auffällige Geräte' `
        -Description $pHealthStat.description `
        -GridPos @{ x = 18; y = 6; w = 6; h = 5 } `
        -CellHeight 'lg' -ShowHeader $false `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qHealthTable)) `
        -Overrides $healthOverrides

    $draftPlugAnchorLines = ($smartPlugs | ForEach-Object {
        $rl = if ($null -ne $_.applianceConfig -and $_.applianceConfig.runningLabel) { $_.applianceConfig.runningLabel } else { 'Ein' }
        "  { deviceId: `"$($_.deviceId)`", name: `"$($_.canonicalName)`", runLabel: `"$rl`", available: -1.0, stateCode: -1.0, switchOn: -1.0 }"
    }) -join ",`n"
    $qPlugUnifiedStatus = @"
import "array"

anchor = array.from(rows: [
$draftPlugAnchorLines
])

dh = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "deviceHealth" and r["_field"] == "available")
  |> filter(fn: (r) =>
$plugOrExpr)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({ deviceId: r.deviceId, name: "", runLabel: "", available: float(v: r._value), stateCode: -1.0, switchOn: -1.0 }))

app = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "stateCode")
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({ deviceId: r.deviceId, name: "", runLabel: "", available: -1.0, stateCode: float(v: r._value), switchOn: -1.0 }))

pm = from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "powerMeter" and r["_field"] == "switchOn")
  |> filter(fn: (r) =>
$plugOrExpr)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> group()
  |> map(fn: (r) => ({ deviceId: r.deviceId, name: "", runLabel: "", available: -1.0, stateCode: -1.0, switchOn: float(v: r._value) }))

union(tables: [anchor, dh, app, pm])
  |> group(columns: ["deviceId"])
  |> reduce(
    identity: { name: "", runLabel: "", available: -1.0, stateCode: -1.0, switchOn: -1.0 },
    fn: (r, accumulator) => ({
      name: if r.name != "" then r.name else accumulator.name,
      runLabel: if r.runLabel != "" then r.runLabel else accumulator.runLabel,
      available: if r.available >= 0.0 then r.available else accumulator.available,
      stateCode: if r.stateCode >= 0.0 then r.stateCode else accumulator.stateCode,
      switchOn: if r.switchOn >= 0.0 then r.switchOn else accumulator.switchOn
    })
  )
  |> map(fn: (r) => ({
    Verbraucher: r.name,
    Status:
      if r.available == 0.0 then "Nicht erreichbar"
      else if r.stateCode == 2.0 then r.runLabel
      else if r.stateCode == 3.0 then "Fertig"
      else if r.stateCode == 1.0 then "Bereit"
      else if r.stateCode == 0.0 then "Aus"
      else if r.switchOn == 1.0 then "Ein"
      else if r.switchOn == 0.0 then "Aus"
      else "–"
  }))
  |> group()
  |> keep(columns: ["Verbraucher", "Status"])
"@
    $qPlugTableFinished = @"
$plugNameFn

from(bucket: "shcbucket")
  |> range(start: -24h)
  |> filter(fn: (r) => r["_measurement"] == "applianceState" and r["_field"] == "finishedAtEpoch")
  |> filter(fn: (r) => float(v: r._value) > 0.0)
  |> group(columns: ["deviceId", "_field"])
  |> last()
  |> map(fn: (r) => ({ Verbraucher: deviceName(id: r.deviceId), "Letztes Ende": float(v: r._value) * 1000.0 }))
  |> group()
  |> keep(columns: ["Verbraucher", "Letztes Ende"])
"@
    $dAllPlugsTrans = @(
        [ordered]@{
            id      = 'joinByField'
            options = [ordered]@{ byField = 'Verbraucher'; mode = 'outer' }
        },
        [ordered]@{
            id      = 'sortBy'
            options = [ordered]@{
                fields = [ordered]@{}
                sort   = @(@{ desc = $false; field = 'Sortierung' })
            }
        },
        [ordered]@{
            id      = 'organize'
            options = [ordered]@{
                excludeByName = [ordered]@{ Sortierung = $true }
                indexByName   = [ordered]@{
                    Verbraucher             = 0
                    Raum                    = 1
                    Status                  = 2
                    'Leistung (W)'          = 3
                    'Letzter Zyklus (kWh)'  = 4
                    'Letzter Zyklus (Min.)' = 5
                    'Letztes Ende'          = 6
                    'Gesamt (kWh)'          = 7
                }
                renameByName  = [ordered]@{
                    'Letzter Zyklus (kWh)'  = 'Zyklus (kWh)'
                    'Letzter Zyklus (Min.)' = 'Dauer (Min.)'
                }
            }
        }
    )
    $dAllPlugsOverrides = @(
        (New-FieldOverride -Name 'Verbraucher' -Properties @(
            [ordered]@{ id = 'custom.width'; value = 140 }
        )),
        (New-FieldOverride -Name 'Raum' -Properties @(
            [ordered]@{ id = 'custom.width'; value = 160 }
        )),
        (New-FieldOverride -Name 'Status' -Properties @(
            [ordered]@{ id = 'custom.align'; value = 'center' },
            [ordered]@{ id = 'custom.width'; value = 135 },
            [ordered]@{
                id    = 'custom.cellOptions'
                value = [ordered]@{ mode = 'basic'; type = 'color-background' }
            },
            [ordered]@{
                id    = 'mappings'
                value = @(
                    [ordered]@{
                        options = [ordered]@{
                            'Aus'              = [ordered]@{ color = '#6E7681'; index = 0 }
                            'Bereit'           = [ordered]@{ color = '#3274D9'; index = 1 }
                            'Läuft'            = [ordered]@{ color = '#FF9830'; index = 2 }
                            'Druckt'           = [ordered]@{ color = '#FF9830'; index = 3 }
                            'Fertig'           = [ordered]@{ color = '#37872D'; index = 4 }
                            'Ein'              = [ordered]@{ color = '#37872D'; index = 5 }
                            'Nicht erreichbar' = [ordered]@{ color = '#EAB839'; index = 6 }
                        }
                        type    = 'value'
                    }
                )
            }
        )),
        (New-FieldOverride -Name 'Leistung (W)' -Properties @(
            [ordered]@{ id = 'unit'; value = 'watt' },
            [ordered]@{ id = 'decimals'; value = 1 },
            [ordered]@{
                id    = 'custom.cellOptions'
                value = [ordered]@{ type = 'color-text' }
            },
            [ordered]@{
                id    = 'thresholds'
                value = [ordered]@{
                    mode  = 'absolute'
                    steps = @(New-ThresholdSteps -Steps @(
                        @{ color = 'text'; value = $null },
                        @{ color = '#FF9830'; value = 10 }
                    ))
                }
            }
        )),
        (New-FieldOverride -Name 'Zyklus (kWh)' -Properties @(
            [ordered]@{ id = 'unit'; value = 'kwatth' },
            [ordered]@{ id = 'decimals'; value = 3 }
        )),
        (New-FieldOverride -Name 'Dauer (Min.)' -Properties @(
            [ordered]@{ id = 'unit'; value = 'm' },
            [ordered]@{ id = 'decimals'; value = 0 }
        )),
        (New-FieldOverride -Name 'Letztes Ende' -Properties @(
            [ordered]@{ id = 'unit'; value = 'dateTimeFromNow' }
        )),
        (New-FieldOverride -Name 'Gesamt (kWh)' -Properties @(
            [ordered]@{ id = 'unit'; value = 'kwatth' },
            [ordered]@{ id = 'decimals'; value = 2 }
        ))
    )
    $dAllPlugs = New-TablePanel -Title 'Steckdosen — Meßdaten & Status (alle 4 Verbraucher)' `
        -Description 'Einheitliche Meßdaten und Betriebszustände für Waschmaschine, Creality, ZS Kompressor und Springer' `
        -GridPos @{ x = 0; y = 11; w = 24; h = 6 } `
        -CellHeight 'md' -ShowHeader $true `
        -Targets @(
            (New-FluxTarget -RefId 'A' -Query $qPlugTableSeed),
            (New-FluxTarget -RefId 'B' -Query $qPlugUnifiedStatus),
            (New-FluxTarget -RefId 'C' -Query $qPlugTablePower),
            (New-FluxTarget -RefId 'D' -Query $qPlugTableCycleKwh),
            (New-FluxTarget -RefId 'E' -Query $qPlugTableCycleMin),
            (New-FluxTarget -RefId 'F' -Query $qPlugTableFinished),
            (New-FluxTarget -RefId 'G' -Query $qPlugTableTotalKwh)
        ) `
        -Transformations $dAllPlugsTrans -Overrides $dAllPlugsOverrides

    # Row 2: Heizung & Raumklima (offen, y um +4 gegenüber Desktop verschoben)
    $dRow2 = New-RowPanel -Title 'Heizung & Raumklima' -Y 17 -Collapsed $false
    $dMatrix = New-TablePanel -Title 'Raum-Matrix (11 Klimaräume)' `
        -Description $pMatrix.description `
        -GridPos @{ x = 0; y = 18; w = 24; h = 13 } `
        -Targets $pMatrix.targets `
        -Transformations $matrixTransformations -Overrides $matrixOverrides
    $dTempHistory = New-TimeseriesPanel -Title 'Temperatur-Verlauf' `
        -Description $pTempHistory.description `
        -GridPos @{ x = 0; y = 31; w = 24; h = 14 } `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qTempHistory)) `
        -Unit 'celsius' -Overrides $tempOverrides
    $dValveHistory = New-TimeseriesPanel -Title 'Ventilstellung' `
        -Description $pValveHistory.description `
        -GridPos @{ x = 0; y = 45; w = 12; h = 12 } `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qValveHistory)) `
        -Unit 'percent' -Min 0 -Max 100 -Overrides $valveOverrides
    $dHumHistory = New-TimeseriesPanel -Title 'Luftfeuchtigkeit' `
        -Description $pHumHistory.description `
        -GridPos @{ x = 12; y = 45; w = 12; h = 12 } `
        -Targets @((New-FluxTarget -RefId 'A' -Query $qHumHistory)) `
        -Unit 'humidity' -Min 0 -Max 100 `
        -ThresholdStyleMode 'area' `
        -ThresholdSteps @(
            @{ color = 'orange'; value = $null },
            @{ color = 'green'; value = 40 },
            @{ color = 'orange'; value = 60 },
            @{ color = 'red'; value = 70 }
        ) `
        -Overrides $humOverrides

    # Rows 3-5: eingeklappt (y konsistent um +4 nachgeführt)
    $dPlugPowerTs = New-TimeseriesPanel -Title 'Leistungsverlauf (W)' -Description $pPlugPowerTs.description `
        -GridPos @{ x = 0; y = 58; w = 12; h = 10 } -Targets $pPlugPowerTs.targets -Unit 'watt' -Min 0 -Overrides $plugColorOverrides
    $dPlugEnergyTs = New-TimeseriesPanel -Title 'Energieverbrauch je Zeitraum (kWh)' -Description $pPlugEnergyTs.description `
        -GridPos @{ x = 12; y = 58; w = 12; h = 10 } -Targets $pPlugEnergyTs.targets -Unit 'kwatth' -Min 0 -DrawStyle 'bars' -FillOpacity 65 -LegendCalcs @('sum', 'lastNotNull', 'max') -Overrides $plugColorOverrides
    $dPlugTable = New-TablePanel -Title 'Verbraucher-Übersicht' -Description $pPlugTable.description `
        -GridPos @{ x = 0; y = 68; w = 24; h = 7 } -Targets $pPlugTable.targets -Transformations $plugTableTransformations -Overrides $plugTableOverrides
    $dRow3 = New-RowPanel -Title 'Energie & Verbraucher' -Y 57 -Collapsed $true -ChildPanels @($dPlugPowerTs, $dPlugEnergyTs, $dPlugTable)

    $dContactTimeline = [ordered]@{
        datasource  = $pContactTimeline.datasource
        description = $pContactTimeline.description
        fieldConfig = $pContactTimeline.fieldConfig
        gridPos     = @{ x = 0; y = 59; w = 24; h = 9 }
        id          = (Get-NextPanelId)
        options     = $pContactTimeline.options
        targets     = $pContactTimeline.targets
        title       = $pContactTimeline.title
        transformations = @()
        type        = 'state-timeline'
    }
    $dPressNow = New-StatPanel -Title 'Luftdruck (aktuell)' -Description $pPressNow.description -GridPos @{ x = 0; y = 68; w = 4; h = 8 } -Unit 'pressurehpa' -Decimals 1 -ColorMode 'value' -ThresholdSteps @(@{ color = '#5794F2'; value = $null }) -Targets $pPressNow.targets
    $dPressTrend = New-StatPanel -Title 'Luftdruck 3h-Tendenz' -Description $pPressTrend.description -GridPos @{ x = 4; y = 68; w = 4; h = 8 } -Unit 'pressurehpa' -Decimals 1 -ColorMode 'value' -ThresholdSteps $pPressTrend.fieldConfig.defaults.thresholds.steps -Targets $pPressTrend.targets
    $dPress7d = New-TimeseriesPanel -Title 'Luftdruck 7-Tage-Verlauf' -Description $pPress7d.description -GridPos @{ x = 8; y = 68; w = 16; h = 8 } -Targets $pPress7d.targets -Unit 'pressurehpa' -TimeFrom '7d' -Overrides $aqaraColorOverrides
    $dRow4 = New-RowPanel -Title 'Türen, Fenster & Wetter' -Y 58 -Collapsed $true -ChildPanels @($dContactTimeline, $dPressNow, $dPressTrend, $dPress7d)

    $dShcHealth = New-TablePanel -Title 'SHC-Gerätegesundheit' -Description $pShcHealth.description -GridPos @{ x = 0; y = 60; w = 24; h = 11 } -Targets $pShcHealth.targets -Overrides $shcHealthOverrides
    $dAqDiag = New-TablePanel -Title 'Aqara-Diagnose' -Description $pAqDiag.description -GridPos @{ x = 0; y = 71; w = 24; h = 8 } -Targets $pAqDiag.targets -Overrides $aqDiagOverrides
    $dAqVolt = New-AqaraDiagTimeseries -Title 'Aqara Batteriespannung' -FieldName 'voltage' -Unit 'mvolt' -GridPos @{ x = 0; y = 79; w = 8; h = 10 }
    $dAqBat = New-AqaraDiagTimeseries -Title 'Aqara Batterie in %' -FieldName 'battery' -Unit 'percent' -GridPos @{ x = 8; y = 79; w = 8; h = 10 }
    $dAqLqi = New-AqaraDiagTimeseries -Title 'Aqara Funkqualität (LQI)' -FieldName 'linkquality' -Unit 'none' -GridPos @{ x = 16; y = 79; w = 8; h = 10 }
    $dRow5 = New-RowPanel -Title 'Sensoren & Technik' -Y 59 -Collapsed $true -ChildPanels @($dShcHealth, $dAqDiag, $dAqVolt, $dAqBat, $dAqLqi)

    $dashboardLinks = @(
        [ordered]@{
            asDropdown  = $false
            icon        = 'external link'
            includeVars = $false
            keepTime    = $true
            tags        = @()
            targetBlank = $false
            title       = 'Produktiv (Desktop)'
            tooltip     = 'Zur produktiven Desktop-Ansicht wechseln'
            type        = 'link'
            url         = '/grafana/d/jaylab-haus-zentrale/jaylab-haus-zentrale'
        },
        [ordered]@{
            asDropdown  = $false
            icon        = 'external link'
            includeVars = $false
            keepTime    = $true
            tags        = @()
            targetBlank = $false
            title       = 'Mobilansicht (Fairphone)'
            tooltip     = 'Zur Smartphone-Ansicht wechseln'
            type        = 'link'
            url         = '/grafana/d/jaylab-haus-zentrale-mobil/jaylab-haus-zentrale-mobil'
        }
    )
    $dashboardTitle = 'Jaylab Haus-Zentrale (Entwurf)'
    $dashboardUid = 'jaylab-haus-zentrale-entwurf'
    $dashboardTags = @('smart-home', 'jaylab', 'entwurf')
    $dashboardPanels = @(
        $dRow1,
        $dWashStatus,
        $dWashDetails,
        $dWashCurve,
        $dDoorsStat,
        $dAlarm,
        $dHealthStat,
        $dAllPlugs,
        $dRow2,
        $dMatrix,
        $dTempHistory,
        $dValveHistory,
        $dHumHistory,
        $dRow3,
        $dRow4,
        $dRow5
    )
    $payloadMessage = 'Entwurfsdashboard Jaylab Haus-Zentrale (überarbeitete Steckdosen- & Waschmaschinen-Meßdaten)'
}

# =========================================================================
# Gesamtes Dashboard-Objekt zusammenstellen
# =========================================================================
$dashboard = [ordered]@{
    annotations         = [ordered]@{
        list = @(
            [ordered]@{
                builtIn    = 1
                datasource = [ordered]@{
                    type = 'grafana'
                    uid  = '-- Grafana --'
                }
                enable     = $true
                hide       = $true
                iconColor  = 'rgba(0, 211, 255, 1)'
                name       = 'Annotations & Alerts'
                target     = [ordered]@{
                    limit    = 100
                    matchAny = $false
                    tags     = @()
                    type     = 'dashboard'
                }
                type       = 'dashboard'
            }
        )
    }
    editable            = $true
    fiscalYearStartMonth = 0
    graphTooltip        = 0
    links               = @($dashboardLinks)
    liveNow             = $false
    panels              = @($dashboardPanels)
    refresh             = '1m'
    schemaVersion       = 37
    style               = 'dark'
    tags                = @($dashboardTags)
    templating          = [ordered]@{
        list = @()
    }
    time                = [ordered]@{
        from = 'now-24h'
        to   = 'now'
    }
    timepicker          = [ordered]@{}
    timezone            = ''
    title               = $dashboardTitle
    uid                 = $dashboardUid
    weekStart           = 'monday'
}

$payload = [ordered]@{
    dashboard = $dashboard
    folderUid = ''
    overwrite = $true
    message   = $payloadMessage
}

if (-not [string]::IsNullOrWhiteSpace($OutputPath)) {
    $resolvedOut = [System.IO.Path]::GetFullPath($OutputPath, (Get-Location).Path)
    $parentDir = Split-Path -Parent $resolvedOut
    if (-not (Test-Path -LiteralPath $parentDir)) {
        $null = New-Item -ItemType Directory -Force -Path $parentDir
    }
    $json = $payload | ConvertTo-Json -Depth 100
    [System.IO.File]::WriteAllText($resolvedOut, $json, [System.Text.UTF8Encoding]::new($false))
} else {
    return $payload
}
