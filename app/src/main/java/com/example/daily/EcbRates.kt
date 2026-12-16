package com.example.daily

import android.util.Xml
import org.json.JSONArray
import org.json.JSONObject
import org.xmlpull.v1.XmlPullParser
import quickies.core.DailyMarket

internal data class DailyRate(val value: Double, val asOf: String, val percentChange: Double?, val history: List<Double>)

internal fun parseDailyRates(xml: String): JSONObject? {
    val parser = Xml.newPullParser()
    parser.setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false)
    parser.setInput(xml.reader())
    val quotes = JSONArray()
    var day: String? = null
    var usd: Double? = null
    var cad: Double? = null
    var depth = 0
    while (quotes.length() < 12 && parser.eventType != XmlPullParser.END_DOCUMENT) {
        if (parser.eventType == XmlPullParser.START_TAG && parser.name == "Cube") {
            val date = parser.getAttributeValue(null, "time")
            if (date != null) {
                day = date
                depth = parser.depth
                usd = null
                cad = null
            } else when (parser.getAttributeValue(null, "currency")) {
                "USD" -> usd = parser.getAttributeValue(null, "rate")?.toDoubleOrNull()
                "CAD" -> cad = parser.getAttributeValue(null, "rate")?.toDoubleOrNull()
            }
        } else if (parser.eventType == XmlPullParser.END_TAG && parser.depth == depth && day != null) {
            val value = DailyMarket.crossRate(usd ?: Double.NaN, cad ?: Double.NaN)
            if (value != null) quotes.put(JSONObject().put("date", day).put("value", value))
            day = null
        }
        parser.next()
    }
    return quotes.takeIf { it.length() > 0 }?.let { JSONObject().put("quotes", it) }
}
