package quickies.core

object DailyMarket {
    const val referenceUrl = "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-hist-90d.xml"
    const val attribution = "Calculated from European Central Bank reference rates"

    fun crossRate(usdPerEuro: Double, cadPerEuro: Double): Double? =
        if (usdPerEuro.isFinite() && cadPerEuro.isFinite() && usdPerEuro > 0 && cadPerEuro > 0) usdPerEuro / cadPerEuro
        else null

    fun change(current: Double, previous: Double): Double? =
        if (current > 0 && previous > 0 && current.isFinite() && previous.isFinite()) (current / previous - 1.0) * 100 else null
}
