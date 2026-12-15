package com.example.data.radio

import com.example.model.RadioStation

private fun station(
    id: String, name: String, url: String, city: String, state: String, category: String,
    language: String, officialSite: String, country: String = "Canada"
) = RadioStation("curated_$id", name, url, country, state = state, tags = category, language = language,
    reliability = 3, sourceWebsite = officialSite, city = city, genre = category)

internal val curatedRadioStations = listOf(
    station("cbc_halifax", "CBC Radio One Halifax", "https://cbcradiolive.akamaized.net/hls/live/2040987/ES_R1AHF/master.m3u8",
        "Halifax", "Nova Scotia", "News", "English", "https://www.cbc.ca/listen/live/radio1/halifax"),
    station("ckul", "96.5 The Breeze · CKUL-FM", "https://newcap.leanstream.co/CKULFM",
        "Halifax", "Nova Scotia", "Music", "English", "https://965thebreeze.com/"),
    station("cioo", "MOVE 100.1 Halifax · CIOO-FM", "https://playerservices.streamtheworld.com/api/livestream-redirect/CIOOFMAAC_SC",
        "Halifax", "Nova Scotia", "Music", "English", "https://www.iheartradio.ca/move/halifax"),
    station("cfrq", "Q104 Halifax · CFRQ-FM", "https://newcap.leanstream.co/CFRQFM",
        "Halifax", "Nova Scotia", "Music", "English", "https://www.q104.ca/"),
    station("ckyr", "RED FM Calgary 106.7 · CKYR-FM", "https://ice10.securenetsystems.net/CKYR",
        "Calgary", "Alberta", "Music", "Punjabi", "https://redfm.ca/"),
    station("cirv", "RED FM Toronto 88.9 · CIRV-FM", "https://ice9.securenetsystems.net/CIRVFM",
        "Toronto", "Ontario", "Music", "Punjabi", "https://redfm.ca/"),
    station("ckye", "RED FM Vancouver 93.1 · CKYE-FM", "https://ice24.securenetsystems.net/CKYE",
        "Surrey", "British Columbia", "Music", "Punjabi", "https://redfm.ca/"),
    station("abc_rn", "ABC Radio National", "https://abc.streamguys1.com/live/rnnsw/icecast.audio",
        "Sydney", "New South Wales", "Talk", "English", "https://www.abc.net.au/radionational/", "Australia")
)

internal fun RadioStation.withVerifiedStationStream(): RadioStation {
    if (isManualRadioStation()) return this
    val normalized = radioSearchKey(name)
    val country = isoRadioCountry(countryCode) ?: isoRadioCountry(this.country)
    val replacement = curatedRadioStations.firstOrNull { candidate ->
        val callsign = candidate.stationUuid.removePrefix("curated_")
        val callSignMatch = callsign in setOf("ckul", "ckyr", "cirv", "ckye", "cioo", "cfrq") &&
            normalized.contains(callsign) && country == "CA" &&
            !normalized.contains("hd2") && !normalized.contains("hd3")
        val brandLocationMatch = country == "CA" && when (callsign) {
            "ckul" -> "breeze" in normalized && ("halifax" in normalized || "halifax" in radioSearchKey(city)) && "965" in normalized
            "ckyr", "cirv", "ckye" -> "redfm" in normalized && radioSearchKey(candidate.state) == radioSearchKey(state) &&
                radioSearchKey(candidate.name.substringBefore('·')).let { it.removePrefix("redfm").trimEnd { c -> c.isDigit() } in normalized }
            else -> false
        }
        callSignMatch || brandLocationMatch
    } ?: return this
    return if (streamUrl == replacement.streamUrl) this else copy(streamUrl = replacement.streamUrl,
        alternativeStreams = (replacement.alternativeStreams + alternativeStreams + streamUrl).mapNotNull(::validRadioUrl)
            .filterNot { it == replacement.streamUrl }.distinct().take(4))
}
