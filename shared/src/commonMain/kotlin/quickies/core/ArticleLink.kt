package quickies.core

object ArticleLink {
    const val host = "quickies.online"
    const val pathPrefix = "/article/"
    private val identity = Regex("[A-Za-z0-9_-]{43}")

    fun acceptsIdentity(value: String): Boolean = identity.matches(value)
    fun path(id: String): String = pathPrefix + id
}
