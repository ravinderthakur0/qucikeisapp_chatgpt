package com.example.audio

import com.example.model.RadioStation

internal enum class AudioSection(val title: String) {
    RADIO("Radio"), BRIEFS("News Briefs"), PODCASTS("Podcasts")
}

data class SpokenTrack(
    val id: String,
    val title: String,
    val publisher: String,
    val url: String,
    val artwork: String = "",
    val durationMs: Long = 0,
    val briefing: Boolean = false,
    val source: String = ""
) {
    internal fun asStation() = RadioStation(id, title, url, "", favicon = artwork)
}

internal data class AudioQueue(val tracks: List<SpokenTrack> = emptyList(), val index: Int = 0) {
    val current get() = tracks.getOrNull(index)
    fun move(from: Int, to: Int): AudioQueue {
        if (from !in tracks.indices || to !in tracks.indices || from == to) return this
        val reordered = tracks.toMutableList().apply { add(to, removeAt(from)) }
        return copy(tracks = reordered, index = reordered.indexOfFirst { it.id == current?.id }.coerceAtLeast(0))
    }
}
