package com.example.data.research

internal enum class ResearchStrength(
    val title: String,
    private val sources: Int,
    private val days: Int,
    private val seconds: Int,
    private val length: String,
    val targetParameters: Int
) {
    INSTANT("Instant", 5, 1, 20, "Simple", 600),
    MEDIUM("Medium", 8, 3, 35, "Short", 1000),
    HIGH("High", 12, 7, 60, "Medium", 1700),
    PRO("Pro", 16, 14, 100, "Detailed", 2700),
    ULTRA("Ultra", 22, 30, 150, "Deep", 4000);

    fun settings(model: DownloadableModel, adminLimit: Int): ResearchSettings {
        val deviceCap = when {
            model.parametersMillions < 1_000 -> 12
            model.parametersMillions < 2_500 -> 20
            else -> 30
        }
        return ResearchSettings(mode = ResearchMode.CUSTOM, count = sources, historyDays = days, seconds = seconds,
            length = length, outputLanguage = "Follow prompt", articleCap = minOf(deviceCap, adminLimit.coerceIn(5, 50)))
    }
}
