# Shell defaults: exported environment values take precedence.
: "${NS_GLOBAL_O:=https://schema.projekt-provider.de/global#}"
: "${NS_GLOBAL_R:=https://data.projekt-provider.de/}"
: "${NS_FAOSTAT_O:=https://schema.projekt-provider.de/faostat#}"
: "${NS_FAOSTAT_R:=https://data.projekt-provider.de/faostat/}"

export NS_GLOBAL_O NS_GLOBAL_R NS_FAOSTAT_O NS_FAOSTAT_R
