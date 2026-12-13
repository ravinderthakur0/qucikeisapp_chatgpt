package com.example.ui.viewmodel

import android.util.Log
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.example.data.radio.RadioBrowserApi
import com.example.data.radio.RadioCategory
import com.example.data.radio.RadioFilters
import com.example.data.radio.matches
import com.example.data.radio.matchesRadio
import com.example.data.radio.WorldwideRadioDirectory
import com.example.data.radio.isManualRadioStation
import com.example.data.radio.validRadioUrl
import com.example.data.repository.QuickiesRepository
import com.example.data.repository.RankingWeights
import com.example.data.rss.RssCategorizer
import com.example.data.rss.StoryCluster
import com.example.data.rss.StoryClusterEngine
import com.example.model.AppConfig
import com.example.model.BetaSettings
import com.example.data.repository.ReaderContent
import com.example.model.CanadianRegion
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.retryWhen
import com.example.model.Article
import com.example.model.BottomTab
import com.example.model.FavoriteStation
import com.example.data.rss.validPhotoUrl
import com.example.data.rss.articleIdentity
import com.google.firebase.functions.FirebaseFunctionsException
import kotlinx.coroutines.delay
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.flowOn
import com.example.model.QuickiesConstants
import com.example.model.RadioStation
import com.example.model.RssFeed
import com.example.model.SavedArticle
import com.example.model.StoryDetailOption
import com.example.model.UiState
import com.example.model.UserProfile
import com.example.util.RelativeTimeFormatter
import com.google.firebase.firestore.FirebaseFirestoreException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

private const val TAG = "QuickiesViewModel"

data class RadioDirectoryState(
    val query: String = "",
    val category: RadioCategory = RadioCategory.POPULAR,
    val filters: RadioFilters = RadioFilters(),
    val favoritesOnly: Boolean = false,
    val favoritesQuery: String = "",
    val loading: Boolean = false,
    val stations: List<RadioStation> = emptyList(),
    val error: String? = null
)

data class ArchiveSearchFilter(
    val query: String = "",
    val category: String = "My Feed",
    val maxAgeDays: Int = 0 // 0 = Any date, 1 = 24h, 7 = 7d, 30 = 30d
)

class QuickiesViewModel(
    private val repository: QuickiesRepository,
    val isAuthenticated: Boolean = true,
    radioApi: RadioBrowserApi = RadioBrowserApi(),
) : ViewModel() {

    private val rankingRevision = MutableStateFlow(0)
    private val _reactions = MutableStateFlow(repository.reader.reactions())
    val reactions = _reactions.asStateFlow()
    private val _hiddenArticles = MutableStateFlow(repository.reader.hidden())
    val hiddenArticles = _hiddenArticles.asStateFlow()

    fun reactToArticle(article: Article, value: Int) {
        repository.reader.record(article, "reaction", value)
        _reactions.value = repository.reader.reactions()
    }

    fun recordReadingSignal(article: Article, signal: String) {
        repository.reader.record(article, signal)
        if (signal == "hide") _hiddenArticles.value = repository.reader.hidden()
    }

    private val _feedCategoryOrder = MutableStateFlow(repository.reader.feedCategoryOrder())
    val feedCategoryOrder = _feedCategoryOrder.asStateFlow()
    private val _hiddenFeedCategories = MutableStateFlow(repository.reader.hiddenFeedCategories())
    val hiddenFeedCategories = _hiddenFeedCategories.asStateFlow()
    private val _personalizationEnabled = MutableStateFlow(repository.reader.personalizationEnabled())
    val personalizationEnabled = _personalizationEnabled.asStateFlow()

    fun moveFeedCategory(category: String, offset: Int) {
        val order = _feedCategoryOrder.value
        val from = order.indexOf(category)
        val to = from + offset
        if (from < 0 || to !in order.indices || to == from) return
        val updated = order.toMutableList().apply { add(to, removeAt(from)) }
        repository.reader.setFeedCategoryOrder(updated)
        _feedCategoryOrder.value = updated
    }

    fun toggleFeedCategoryVisibility(category: String) {
        if (category !in _feedCategoryOrder.value) return
        val hidden = _hiddenFeedCategories.value
        val updated = if (category in hidden) hidden - category else hidden + category
        if (category in updated && _selectedCategory.value == category) selectCategory("My Feed")
        repository.reader.setHiddenFeedCategories(updated)
        _hiddenFeedCategories.value = updated
    }

    fun setPersonalizationEnabled(enabled: Boolean) {
        repository.reader.setPersonalizationEnabled(enabled)
        _personalizationEnabled.value = enabled
        rankingRevision.value += 1
    }

    fun resetPersonalization() {
        repository.reader.clearPersonalization()
        _hiddenArticles.value = emptySet()
        rankingRevision.value += 1
        showMessage("Personalization reset")
    }

    private val _selectedTab = MutableStateFlow(BottomTab.NEWS)
    val selectedTab: StateFlow<BottomTab> = _selectedTab.asStateFlow()

    private val _selectedCategory = MutableStateFlow("My Feed")
    val selectedCategory: StateFlow<String> = _selectedCategory.asStateFlow()

    private val _darkCardTheme = MutableStateFlow(repository.localDarkMode())
    val darkCardTheme: StateFlow<Boolean> = _darkCardTheme.asStateFlow()

    private val _isAdmin = MutableStateFlow(false)
    val isAdmin: StateFlow<Boolean> = _isAdmin.asStateFlow()

    private val _showAdminConsole = MutableStateFlow(false)
    val showAdminConsole: StateFlow<Boolean> = _showAdminConsole.asStateFlow()

    private val _snackbarMessage = MutableStateFlow<String?>(null)
    val snackbarMessage: StateFlow<String?> = _snackbarMessage.asStateFlow()

    private val _offlineBanner = MutableStateFlow(false)
    val offlineBanner: StateFlow<Boolean> = _offlineBanner.asStateFlow()

    private val nationalContent = MutableStateFlow<List<ReaderContent>>(emptyList())
    private val regionalContent = MutableStateFlow<List<ReaderContent>>(emptyList())
    private val contentTime = MutableStateFlow(System.currentTimeMillis())
    private val administratorStations = MutableStateFlow<List<RadioStation>>(emptyList())
    private val dismissed = MutableStateFlow(repository.dismissedAnnouncements())

    fun dismissAnnouncement(id: String) {
        repository.dismissAnnouncement(id)
        dismissed.value = repository.dismissedAnnouncements()
    }

    private val _localRegion = MutableStateFlow(repository.selectedRegion())
    val localRegion = _localRegion.asStateFlow()
    private val activeRssSourceIds = MutableStateFlow(repository.activeRssSourceIds(_localRegion.value))

    fun chooseRegion(region: CanadianRegion) {
        repository.saveRegion(region)
        _localRegion.value = region
        activeRssSourceIds.value = repository.activeRssSourceIds(region)
        refreshLocalRss(region)
    }

    private var localRssJob: Job? = null
    private fun refreshLocalRss(region: CanadianRegion) {
        localRssJob?.cancel()
        localRssJob = viewModelScope.launch {
            repository.fetchLivePublicRssAndCache(force = false, region = region)
            activeRssSourceIds.value = repository.activeRssSourceIds(_localRegion.value)
        }
    }

    private val _publicRssArticles = MutableStateFlow<List<Article>>(emptyList())
    private val _publicRssLoading = MutableStateFlow(true)
    val isRefreshingFeed: StateFlow<Boolean> = _publicRssLoading.asStateFlow()

    private val livePublishedState = repository.observePublishedArticles()
        .map<List<Article>, UiState<List<Article>>> { UiState.Success(it) }
        .catch { emit(UiState.Success(emptyList())) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), UiState.Loading)

    private val cachedArticles: StateFlow<List<Article>> = repository.observeCachedArticles()
        .stateIn(
            scope = viewModelScope,
            started = SharingStarted.WhileSubscribed(5000L),
            initialValue = emptyList()
        )

    private val _appConfig = MutableStateFlow(repository.cachedEditorial())
    val appConfig = _appConfig.asStateFlow()
    private val _betaSettings = MutableStateFlow<BetaSettings?>(null)
    internal val betaSettings = _betaSettings.asStateFlow()

    internal fun saveBetaSettings(settings: BetaSettings) {
        viewModelScope.launch {
            _adminBusy.value = true
            try {
                repository.saveBetaSettings(settings)
                _appConfig.value = repository.cachedEditorial()
                _betaSettings.value = settings
                showMessage("Beta settings saved")
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: Exception) {
                showMessage(failure.localizedMessage ?: "Unable to save beta settings")
            } finally {
                _adminBusy.value = false
            }
        }
    }

    val userProfile: StateFlow<UserProfile> = if (isAuthenticated) {
        repository.observeUserProfile()
            .catch { error ->
                val firestoreError = generateSequence(error) { it.cause }
                    .filterIsInstance<FirebaseFirestoreException>()
                    .firstOrNull()
                if (firestoreError == null && error is CancellationException) throw error
                emit(UserProfile())
            }
            .stateIn(
                scope = viewModelScope,
                started = SharingStarted.WhileSubscribed(5000L),
                initialValue = UserProfile()
            )
    } else {
        MutableStateFlow(UserProfile()).asStateFlow()
    }

    val savedArticles: StateFlow<List<SavedArticle>> = repository.observeLocalSavedArticles()
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    val favoriteStations: StateFlow<List<FavoriteStation>> = if (isAuthenticated) {
        repository.observeFavoriteStations()
            .catch { error ->
                val firestoreError = generateSequence(error) { it.cause }
                    .filterIsInstance<FirebaseFirestoreException>()
                    .firstOrNull()
                if (firestoreError == null && error is CancellationException) throw error
                emit(emptyList())
            }
            .stateIn(
                scope = viewModelScope,
                started = SharingStarted.WhileSubscribed(5000L),
                initialValue = emptyList()
            )
    } else {
        flowOf(emptyList<FavoriteStation>()).stateIn(
            scope = viewModelScope,
            started = SharingStarted.WhileSubscribed(5000L),
            initialValue = emptyList()
        )
    }

    val localFavoriteStations: StateFlow<List<RadioStation>> = repository.observeLocalFavoriteStations()
        .stateIn(
            scope = viewModelScope,
            started = SharingStarted.WhileSubscribed(5000L),
            initialValue = emptyList()
        )

    private val currentContent = combine(nationalContent, regionalContent, localRegion, contentTime) { national, regional, region, now ->
        (national + regional.filter { it.region == region?.name }).filter { it.active(now) }
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(0), emptyList())

    internal val announcement = combine(currentContent, dismissed) { items, hidden ->
        items.filter { it.kind == "announcement" && it.id !in hidden }.maxByOrNull { it.starts }
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(0), null)

    val sponsoredCards = combine(livePublishedState, appConfig, currentContent) { state, config, content ->
        if (!config.sponsorshipsEnabled) emptyList()
        else ((state as? UiState.Success)?.data.orEmpty().filter { it.sponsored } +
            content.filter { it.kind == "sponsor" }.map { it.article }).distinctBy { it.id }
            .sortedWith(compareByDescending<Article> { it.sponsorPriority }.thenByDescending { it.publishedAtMs })
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    private val rawSourceArticles: StateFlow<UiState<List<Article>>> = combine(
        livePublishedState,
        _publicRssLoading,
        cachedArticles,
        activeRssSourceIds,
        currentContent
    ) { liveState, rssLoading, cached, sourceIds, content ->
        val firestoreLive = (liveState as? UiState.Success)?.data.orEmpty()
        val combinedRaw = (content.filter { it.kind == "article" }.map { item ->
            if (item.region == "national") item.article else item.article.copy(feedId = "local-" + item.region + "-custom")
        } + firestoreLive + cached.filter { it.feedId == null || it.feedId in sourceIds })
            .distinctBy { it.id to it.feedId?.takeIf { feed -> feed.startsWith("local-") } }.filter { validPhotoUrl(it.imageUrl) != null && it.feedId?.startsWith("bbc_") != true }
        if (combinedRaw.isEmpty() && rssLoading) {
            UiState.Loading
        } else {
            UiState.Success(combinedRaw.filterNot { it.sponsored })
        }
    }.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(5000L),
        initialValue = UiState.Loading
    )

    /**
     * Pre-clustered and pre-filtered map for every category tab so HorizontalPager swipes
     * between categories instantaneously with zero recomputation lag.
     */
    val clustersByCategoryState: StateFlow<UiState<Map<String, List<StoryCluster>>>> =
        combine(rawSourceArticles, appConfig, rankingRevision, hiddenFeedCategories, localRegion) { rawState, config, _, hiddenCategories, region ->
            when (rawState) {
                is UiState.Loading -> UiState.Loading
                is UiState.Error -> UiState.Error(rawState.message)
                is UiState.Success -> {
                    val national = rawState.data.filter { it.feedId?.startsWith("local-") != true }
                    val local = region?.let { chosen -> rawState.data.filter { it.feedId?.startsWith(chosen.feedPrefix) == true } }.orEmpty()
                    val allClustered = StoryClusterEngine.clusterArticles(national, config.detectDuplicates, config.clusterStories, repository.sourcePriorities())
                    val map = QuickiesConstants.TOPIC_FILTERS.associateWith { topic ->
                        if (topic == "My Feed" || topic == "All") {
                            if (topic == "My Feed") {
                                val weights = RankingWeights(config.freshnessWeight, config.interestWeight,
                                    config.importanceWeight, config.unreadWeight, config.discoveryWeight)
                                val visible = allClustered.filterNot { cluster ->
                                    RssCategorizer.normalizeCategory(cluster.leadArticle.category) in hiddenCategories
                                }
                                repository.reader.rank(visible, weights).take(config.myFeedLimit.toInt())
                            } else allClustered
                        } else {
                            val normalizedTopic = RssCategorizer.normalizeCategory(topic)
                            allClustered.filter { cluster ->
                                cluster.allArticles.any { article ->
                                    RssCategorizer.normalizeCategory(article.category)
                                        .equals(normalizedTopic, ignoreCase = true)
                                }
                            }
                        }
                    }
                    UiState.Success(map + ("Local" to StoryClusterEngine.clusterArticles(local, config.detectDuplicates, config.clusterStories)))
                }
            }
        }
        .flowOn(Dispatchers.Default)
        .stateIn(
            scope = viewModelScope,
            started = SharingStarted.WhileSubscribed(5000L),
            initialValue = UiState.Loading
        )

    val visibleClustersState: StateFlow<UiState<List<StoryCluster>>> = combine(
        clustersByCategoryState,
        selectedCategory
    ) { mapState, category ->
        when (mapState) {
            is UiState.Loading -> UiState.Loading
            is UiState.Error -> UiState.Error(mapState.message)
            is UiState.Success -> UiState.Success(mapState.data[category].orEmpty())
        }
    }.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(5000L),
        initialValue = UiState.Loading
    )

    val allSearchableArchive: StateFlow<List<Article>> = combine(
        livePublishedState,
        _publicRssArticles,
        cachedArticles
    ) { liveState, publicRss, cached ->
        val live = (liveState as? UiState.Success)?.data.orEmpty()
        (live + publicRss + cached)
            .distinctBy { it.id.ifBlank { it.originalUrl } }
            .sortedByDescending { it.publishedAtMs }
    }.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(5000L),
        initialValue = emptyList()
    )

    // --- RADIO STATE ---
    private val worldwideRadio = WorldwideRadioDirectory(radioApi)
    private val _radioDirectory = MutableStateFlow(RadioDirectoryState())
    private val _manualStations = MutableStateFlow(repository.localRadio.stations())
    val manualStations = _manualStations.asStateFlow()
    private val _manualRadioFavorites = MutableStateFlow(repository.localRadio.favorites())
    val manualRadioFavorites = _manualRadioFavorites.asStateFlow()
    private val _recentStations = MutableStateFlow(repository.localRadio.recent())
    val recentStations = _recentStations.asStateFlow()
    val radioDirectory: StateFlow<RadioDirectoryState> = _radioDirectory.asStateFlow()
    private var radioSearchJob: Job? = null

    // --- STORY DETAILS SHEET STATE ---
    private val _detailCluster = MutableStateFlow<StoryCluster?>(null)
    val detailCluster: StateFlow<StoryCluster?> = _detailCluster.asStateFlow()

    private val _detailInitialTab = MutableStateFlow(StoryDetailOption.ALL_SOURCES)
    val detailInitialTab: StateFlow<StoryDetailOption> = _detailInitialTab.asStateFlow()

    private val _archiveFilter = MutableStateFlow(ArchiveSearchFilter())
    val archiveFilter: StateFlow<ArchiveSearchFilter> = _archiveFilter.asStateFlow()

    private val _customAiPrompt = MutableStateFlow(repository.customAiPrompt())
    val customAiPrompt = _customAiPrompt.asStateFlow()
    fun saveCustomAiPrompt(value: String) {
        repository.saveCustomAiPrompt(value)
        _customAiPrompt.value = repository.customAiPrompt()
    }


    // --- ADMIN STATE (LAZILY ATTACHED ONLY WHEN VERIFIED ADMIN) ---
    private val _adminFeeds = MutableStateFlow<List<RssFeed>>(emptyList())
    val adminFeeds: StateFlow<List<RssFeed>> = _adminFeeds.asStateFlow()

    private val _adminArticles = MutableStateFlow<List<Article>>(emptyList())
    val adminArticles: StateFlow<List<Article>> = _adminArticles.asStateFlow()

    private val _adminBusy = MutableStateFlow(false)
    val adminBusy: StateFlow<Boolean> = _adminBusy.asStateFlow()

    private var adminFeedJob: Job? = null
    private var adminArticleJob: Job? = null
    private var publicRssJob: Job? = null

    init {
        if (isAuthenticated) {
            viewModelScope.launch {
                repository.ensureUserProfile()
                val admin = repository.checkIsAdmin()
                _isAdmin.value = admin
                if (admin) {
                    startAdminObservers()
                }
            }
            viewModelScope.launch {
                try {
                    _darkCardTheme.value = repository.restoreLegacyDarkMode()
                    repository.importLegacyBookmarks()
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (failure: Exception) {
                    Log.w(TAG, "Could not import legacy bookmarks", failure)
                }
            }
        }

    }

    fun refreshPublicLiveRss(userTriggered: Boolean = true) {
        if (userTriggered && selectedCategory.value == "Local") localRegion.value?.let(::refreshLocalRss)
        com.example.diagnostics.Diagnostics.event(com.example.diagnostics.DiagnosticChannel.APP, "QuickiesViewModel.refreshPublicLiveRss", "userTriggered=$userTriggered")
        if (publicRssJob?.isActive == true) return
        publicRssJob = viewModelScope.launch {
            _publicRssLoading.value = true
            try {
                val fresh = repository.fetchLivePublicRssAndCache(force = userTriggered)
                activeRssSourceIds.value = repository.activeRssSourceIds(localRegion.value)
                if (fresh.isNotEmpty()) {
                    _publicRssArticles.value = fresh
                    viewModelScope.launch { repository.refreshPopularity(fresh.map { it.id }) }
                    _offlineBanner.value = false
                } else {
                    _offlineBanner.value = true
                    if (userTriggered) {
                        showMessage("Could not reach RSS feeds right now — showing cached stories")
                    }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "Public multi-source RSS refresh failed", e)
                _offlineBanner.value = true
                if (userTriggered) {
                    showMessage("Network unavailable — showing cached stories")
                }
            } finally {
                _publicRssLoading.value = false
            }
        }
    }

    private fun startAdminObservers() {
        adminFeedJob?.cancel()
        adminArticleJob?.cancel()
        adminFeedJob = viewModelScope.launch {
            repository.observeAdminFeeds()
                .catch { error ->
                    val firestoreError = generateSequence(error) { it.cause }
                        .filterIsInstance<FirebaseFirestoreException>()
                        .firstOrNull()
                    if (firestoreError == null && error is CancellationException) throw error
                    Log.e(TAG, "Admin feeds stream failed", error)
                }
                .collect { _adminFeeds.value = it }
        }
        adminArticleJob = viewModelScope.launch {
            repository.observeAdminArticles()
                .catch { error ->
                    val firestoreError = generateSequence(error) { it.cause }
                        .filterIsInstance<FirebaseFirestoreException>()
                        .firstOrNull()
                    if (firestoreError == null && error is CancellationException) throw error
                    Log.e(TAG, "Admin articles stream failed", error)
                }
                .collect { _adminArticles.value = it }
        }
    }

    // --- NAVIGATION & THEME ---

    suspend fun refreshWhileForeground(): Unit = coroutineScope {
        launch { repository.observeReaderContent("national").retryWhen { _, _ -> delay(60_000); true }.collect { nationalContent.value = it } }
        launch {
            localRegion.collectLatest { region ->
                regionalContent.value = emptyList()
                if (region != null) repository.observeReaderContent(region.name).retryWhen { _, _ -> delay(60_000); true }
                    .collect { regionalContent.value = it }
            }
        }
        launch {
            repository.observeAdminRadio().retryWhen { _, _ -> delay(60_000); true }.collect { stations ->
                if (administratorStations.value != stations) {
                    administratorStations.value = stations
                    if (selectedTab.value == BottomTab.RADIO) loadRadioStations()
                }
            }
        }
        launch { while (true) { contentTime.value = System.currentTimeMillis(); delay(15_000) } }
        try {
            while (true) {
                refreshPublicLiveRss(userTriggered = false)
                _appConfig.value = repository.refreshEditorial()
                if (selectedCategory.value == "Local") localRegion.value?.let(::refreshLocalRss)
                repository.flushEngagement()
                delay(appConfig.value.activeRefreshMinutes * 60_000L)
            }
        } finally {
            publicRssJob?.cancel()
            localRssJob?.cancel()
        }
    }

    fun networkAvailable() {
        refreshPublicLiveRss(userTriggered = false)
        if (selectedCategory.value == "Local") localRegion.value?.let(::refreshLocalRss)
    }

    fun selectTab(tab: BottomTab) {
        com.example.diagnostics.Diagnostics.event(com.example.diagnostics.DiagnosticChannel.APP, "QuickiesViewModel.selectTab", "requested=${tab.name}")
        _selectedTab.value = tab
    }

    fun selectCategory(category: String) {
        if (_selectedCategory.value == category) return
        _selectedCategory.value = if (category in _hiddenFeedCategories.value) "My Feed" else category
        if (category == "Local") localRegion.value?.let(::refreshLocalRss)
    }

    fun toggleCardTheme() {
        val next = !_darkCardTheme.value
        _darkCardTheme.value = next
        repository.saveLocalDarkMode(next)
    }

    fun clearReadingCache() {
        viewModelScope.launch {
            repository.clearReadingCache()
            _publicRssArticles.value = emptyList()
            showMessage("Reading cache cleared")
        }
    }

    fun openAdminConsole() {
        if (_isAdmin.value) {
            _showAdminConsole.value = true
            viewModelScope.launch {
                try { _betaSettings.value = repository.loadBetaSettings() }
                catch (cancelled: CancellationException) { throw cancelled }
                catch (_: Exception) { showMessage("Unable to load beta settings") }
            }
        } else {
            showMessage("Admin console requires a verified editorial admin account.")
        }
    }

    fun closeAdminConsole() {
        _showAdminConsole.value = false
    }

    fun consumeSnackbar() {
        _snackbarMessage.value = null
    }

    fun showMessage(msg: String) {
        _snackbarMessage.value = msg
    }

    // --- SAVING ARTICLES ---

    fun toggleSave(article: Article) {
        viewModelScope.launch {
            val result = repository.toggleSaveArticle(article)
            result.onSuccess { nowSaved ->
                if (nowSaved) recordReadingSignal(article, "bookmark")
            }.onFailure { err ->
                showMessage(err.localizedMessage ?: "Could not update saved story")
            }
        }
    }

    // --- RADIO DIRECTORY & FAVORITES ---

    fun openRadioDirectory() {
        if (radioSearchJob == null) loadRadioStations()
    }

    fun updateRadioQuery(query: String) {
        val current = _radioDirectory.value
        val text = query.take(100)
        if (current.favoritesOnly) {
            _radioDirectory.value = current.copy(favoritesQuery = text)
        } else {
            _radioDirectory.value = current.copy(query = text)
            loadRadioStations(debounce = true)
        }
    }

    fun selectRadioCategory(category: RadioCategory, query: String = "") {
        _radioDirectory.value = _radioDirectory.value.copy(category = category, query = query, favoritesOnly = false)
        loadRadioStations()
    }

    fun toggleRadioFavoritesFilter(favoritesOnly: Boolean) {
        val current = _radioDirectory.value
        if (current.favoritesOnly == favoritesOnly) return
        _radioDirectory.value = current.copy(favoritesOnly = favoritesOnly, favoritesQuery = "")
        if (favoritesOnly) radioSearchJob?.cancel() else loadRadioStations()
    }

    fun setRadioFilters(filters: RadioFilters) {
        if (_radioDirectory.value.filters == filters) return
        _radioDirectory.value = _radioDirectory.value.copy(filters = filters)
        loadRadioStations()
    }

    fun reloadRadioStations() = loadRadioStations(refresh = true)

    private fun loadRadioStations(debounce: Boolean = false, refresh: Boolean = false) {
        radioSearchJob?.cancel()
        val request = _radioDirectory.value
        val op = com.example.diagnostics.Diagnostics.id()
        val began = android.os.SystemClock.elapsedRealtime()
        com.example.diagnostics.Diagnostics.event(com.example.diagnostics.DiagnosticChannel.RADIO, "QuickiesViewModel.loadRadioStations", "start queryChars=${request.query.length} category=${request.category.name} refresh=$refresh", op)
        _radioDirectory.value = request.copy(loading = true, stations = emptyList(), error = null)
        radioSearchJob = viewModelScope.launch {
            if (debounce) delay(325)
            val query = request.query.trim()
            val configured = administratorStations.value.filter { station ->
                request.filters.matches(station) && matchesRadio(station, query, request.category)
            }
            _radioDirectory.value = _radioDirectory.value.copy(stations = configured)
            var available = configured.isNotEmpty()
            worldwideRadio.search(request.query.trim(), request.category, request.filters, refresh).collect { update ->
                available = configured.isNotEmpty() || update.anySourceAvailable
                _radioDirectory.value = _radioDirectory.value.copy(stations = (configured + update.stations).distinctBy { it.streamUrl })
            }
            com.example.diagnostics.Diagnostics.event(com.example.diagnostics.DiagnosticChannel.RADIO, "QuickiesViewModel.loadRadioStations", "available=$available stations=${_radioDirectory.value.stations.size} durationMs=${android.os.SystemClock.elapsedRealtime() - began}", op)
            _radioDirectory.value = _radioDirectory.value.copy(loading = false,
                error = if (available) null else "Live directories are unavailable. You can retry or play a saved station.")
        }
    }

    fun saveManualStation(id: String?, name: String, url: String, language: String, country: String): Boolean {
        val safeUrl = validRadioUrl(url) ?: return false
        if (name.isBlank()) return false
        val station = RadioStation(id ?: "manual_${java.util.UUID.randomUUID()}", name.trim().take(145),
            safeUrl, country.trim().take(95), language = language.trim().take(120))
        return runCatching {
            repository.localRadio.save(station)
            com.example.diagnostics.Diagnostics.event(com.example.diagnostics.DiagnosticChannel.RADIO, "QuickiesViewModel.saveManualStation", "saved id=${station.stationUuid} origin=${com.example.diagnostics.Diagnostics.url(station.streamUrl)}")
            _manualStations.value = repository.localRadio.stations()
            _recentStations.value = repository.localRadio.recent()
            true
        }.getOrElse {
            showMessage(it.message ?: "Could not save the station")
            false
        }
    }

    fun deleteManualStation(station: RadioStation) {
        repository.localRadio.delete(station.stationUuid)
        _manualStations.value = repository.localRadio.stations()
        _manualRadioFavorites.value = repository.localRadio.favorites()
        _recentStations.value = repository.localRadio.recent()
    }

    fun rememberRadioPlayback(station: RadioStation) {
        repository.localRadio.recordPlayback(station)
        _recentStations.value = repository.localRadio.recent()
    }

    fun toggleFavoriteStation(station: RadioStation) {
        com.example.diagnostics.Diagnostics.event(com.example.diagnostics.DiagnosticChannel.RADIO, "QuickiesViewModel.toggleFavoriteStation", "station=${station.stationUuid} name=${station.name}")
        if (station.isManualRadioStation()) {
            repository.localRadio.toggleFavorite(station.stationUuid)
            _manualRadioFavorites.value = repository.localRadio.favorites()
            return
        }
        val favIds = (favoriteStations.value.map { it.stationUuid } +
            localFavoriteStations.value.map { it.stationUuid }).toSet()
        val isFav = station.stationUuid in favIds
        viewModelScope.launch {
            val result = repository.toggleFavoriteStation(station, isFav)
            result.onFailure { err ->
                showMessage(err.localizedMessage ?: "Could not update favorite station")
            }
        }
    }

    // --- STORY DETAILS (ALL SOURCES + FREE ARCHIVE + AI PLUS + CHATGPT) ---

    fun openStoryDetails(
        cluster: StoryCluster,
        preferredTab: StoryDetailOption? = null
    ) {
        val article = cluster.leadArticle
        _detailCluster.value = cluster
        _detailInitialTab.value = preferredTab
            ?: if (cluster.totalSources > 1) StoryDetailOption.ALL_SOURCES else StoryDetailOption.FREE_ARCHIVE

        val initialKeywords = article.headline
            .split(Regex("\\s+"))
            .filter { it.length >= 5 }
            .take(2)
            .joinToString(" ")
        _archiveFilter.value = ArchiveSearchFilter(
            query = initialKeywords,
            category = "My Feed",
            maxAgeDays = 0
        )
    }

    fun openStoryDetailsForArticle(article: Article) {
        val cluster = StoryCluster(
            clusterId = article.id.ifBlank { article.canonicalHash },
            leadArticle = article,
            relatedSources = emptyList()
        )
        openStoryDetails(cluster, StoryDetailOption.FREE_ARCHIVE)
    }

    fun closeStoryDetails() {
        _detailCluster.value = null
    }

    fun updateArchiveFilter(filter: ArchiveSearchFilter) {
        _archiveFilter.value = filter
    }

    fun searchArchive(article: Article?, filter: ArchiveSearchFilter): List<Article> {
        val archive = allSearchableArchive.value
        val nowMs = System.currentTimeMillis()
        val terms = filter.query.trim().lowercase().split(Regex("\\s+")).filter { it.length >= 2 }
        return archive.filter { candidate ->
            if (article != null && candidate.id == article.id) return@filter false
            val catMatch = filter.category == "My Feed" || filter.category == "All" ||
                RssCategorizer.normalizeCategory(candidate.category)
                    .equals(RssCategorizer.normalizeCategory(filter.category), ignoreCase = true)
            val ageMatch = if (filter.maxAgeDays <= 0) {
                true
            } else {
                val cutoff = nowMs - filter.maxAgeDays * 86_400_000L
                candidate.publishedAtMs >= cutoff
            }
            val textMatch = if (terms.isEmpty()) {
                true
            } else {
                val haystack = "${candidate.headline} ${candidate.summary} ${candidate.publisher}".lowercase()
                terms.any { it in haystack }
            }
            catMatch && ageMatch && textMatch
        }
    }

    fun addFeedAndOptionallyTest(
        name: String,
        url: String,
        category: String,
        publishMode: String,
        showImages: Boolean,
        creditText: String?
    ) {
        viewModelScope.launch {
            _adminBusy.value = true
            val res = repository.addRssFeed(
                name = name,
                url = url,
                category = category,
                publishMode = publishMode,
                enabled = true,
                showImages = showImages,
                creditText = creditText
            )
            _adminBusy.value = false
            res.onSuccess {
                showMessage("Feed \"$name\" added in ${publishMode.uppercase()} mode.")
            }.onFailure { err ->
                showMessage(err.localizedMessage ?: "Failed to add RSS feed.")
            }
        }
    }

    fun testFeedUrl(url: String, onResult: (String) -> Unit) {
        viewModelScope.launch {
            _adminBusy.value = true
            val res = repository.testRssFeed(url)
            _adminBusy.value = false
            res.onSuccess { parsed ->
                val sampleTitle = parsed.items.firstOrNull()?.headline ?: "No items"
                onResult("OK: ${parsed.items.size} items found. Latest: \"$sampleTitle\"")
            }.onFailure { err ->
                onResult("Error: ${err.localizedMessage ?: "Could not parse feed"}")
            }
        }
    }

    fun toggleFeedEnabled(feed: RssFeed) {
        viewModelScope.launch {
            repository.updateRssFeed(
                feedId = feed.id,
                name = feed.name,
                url = feed.url,
                category = feed.category,
                publishMode = feed.publishMode,
                enabled = !feed.enabled,
                showImages = feed.showImages,
                creditText = feed.creditText
            ).onFailure { showMessage(it.localizedMessage ?: "Failed to update feed") }
        }
    }

    fun updateFeed(
        feedId: String,
        name: String,
        url: String,
        category: String,
        publishMode: String,
        enabled: Boolean,
        showImages: Boolean,
        creditText: String?
    ) {
        viewModelScope.launch {
            _adminBusy.value = true
            val res = repository.updateRssFeed(feedId, name, url, category, publishMode, enabled, showImages, creditText)
            _adminBusy.value = false
            res.onSuccess { showMessage("Feed \"$name\" updated") }
                .onFailure { showMessage(it.localizedMessage ?: "Failed to update feed") }
        }
    }

    fun deleteFeed(feed: RssFeed) {
        viewModelScope.launch {
            repository.deleteRssFeed(feed.id)
                .onSuccess { showMessage("Deleted feed \"${feed.name}\"") }
                .onFailure { showMessage(it.localizedMessage ?: "Failed to delete feed") }
        }
    }

    fun refreshFeed(feed: RssFeed) {
        viewModelScope.launch {
            _adminBusy.value = true
            val res = repository.refreshRssFeed(feed)
            _adminBusy.value = false
            res.onSuccess { summary ->
                showMessage(
                    "${summary.feedName}: ${summary.fetchedCount} photographed stories available"
                )
            }.onFailure { err ->
                showMessage("${feed.name} refresh failed: ${err.localizedMessage ?: "Network error"} (existing stories preserved)")
            }
        }
    }

    fun refreshAllEnabledFeeds() {
        val enabledFeeds = _adminFeeds.value.filter { it.enabled }
        if (enabledFeeds.isEmpty()) {
            showMessage("No enabled RSS feeds to refresh.")
            return
        }
        viewModelScope.launch {
            _adminBusy.value = true
            var totalNew = 0
            var failures = 0
            for (feed in enabledFeeds) {
                val res = repository.refreshRssFeed(feed)
                res.onSuccess {
                    totalNew += it.fetchedCount
                }.onFailure { failures++ }
            }
            _adminBusy.value = false
            showMessage("Refreshed ${enabledFeeds.size} feeds: $totalNew photographed stories, $failures errors")
        }
    }

    fun approveArticle(article: Article) {
        viewModelScope.launch {
            repository.updateArticleStatus(article.id, "published")
                .onSuccess { showMessage("Published to live Quickies feed") }
                .onFailure { showMessage(it.localizedMessage ?: "Failed to publish") }
        }
    }

    fun unpublishArticle(article: Article) {
        viewModelScope.launch {
            repository.updateArticleStatus(article.id, "unpublished")
                .onSuccess { showMessage("Unpublished story") }
                .onFailure { showMessage(it.localizedMessage ?: "Failed to unpublish") }
        }
    }

    fun deleteArticle(article: Article) {
        viewModelScope.launch {
            repository.deleteArticle(article.id)
                .onSuccess { showMessage("Deleted story") }
                .onFailure { showMessage(it.localizedMessage ?: "Failed to delete story") }
        }
    }

    fun createManualStory(
        headline: String,
        summary: String,
        category: String,
        publisher: String,
        author: String?,
        creditText: String?,
        originalUrl: String,
        imageUrl: String?,
        showImage: Boolean,
        publishImmediately: Boolean,
        sponsored: Boolean
    ) {
        viewModelScope.launch {
            _adminBusy.value = true
            val res = repository.createManualArticle(
                headline, summary, category, publisher, author, creditText,
                originalUrl, imageUrl, showImage, publishImmediately, sponsored
            )
            _adminBusy.value = false
            res.onSuccess {
                showMessage(if (publishImmediately) "Manual story published" else "Manual story added to Review Queue")
            }.onFailure {
                showMessage(it.localizedMessage ?: "Failed to create story")
            }
        }
    }

}
