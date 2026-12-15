package com.example

import android.content.Intent
import android.graphics.Color
import androidx.compose.runtime.LaunchedEffect
import com.example.model.Article
import com.example.sharing.readSharedArticle
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.lifecycle.ViewModelStore
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.example.data.repository.QuickiesRepository
import com.example.firebase.configureAppCheck
import com.example.ui.screens.QuickiesAppShell
import com.example.ui.theme.QuickiesTheme
import com.example.ui.viewmodel.QuickiesViewModel
import com.google.firebase.Firebase
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.auth

class MainActivity : ComponentActivity() {
    private var pendingSharedArticle by mutableStateOf<Article?>(null)

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        pendingSharedArticle = intent.data?.let(::readSharedArticle)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pendingSharedArticle = intent.data?.let(::readSharedArticle)

        // STEP 1: Configure Firebase App Check with launch intent BEFORE setContent, ViewModels, or Firebase ops
        configureAppCheck(this, intent)

        // Always-dark top & bottom system chrome matching #111315
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(Color.TRANSPARENT)
        )

        setContent {
            QuickiesTheme {
                QuickiesRoot(pendingSharedArticle) {
                    pendingSharedArticle = null
                    intent.data = null
                }
            }
        }
    }
}

@Composable
private fun QuickiesRoot(sharedArticle: Article?, onLinkHandled: () -> Unit) {
    val context = LocalContext.current

    val firebaseAuth = remember { runCatching { Firebase.auth }.getOrNull() }
    var currentUser by remember { mutableStateOf(firebaseAuth?.currentUser) }

    DisposableEffect(firebaseAuth) {
        if (firebaseAuth == null) return@DisposableEffect onDispose {}
        val listener = FirebaseAuth.AuthStateListener { currentUser = it.currentUser }
        firebaseAuth.addAuthStateListener(listener)
        onDispose { firebaseAuth.removeAuthStateListener(listener) }
    }

    val accountId = currentUser?.takeUnless { it.isAnonymous }?.uid
    // Keep an existing Google session available for legacy saved-data migration.
    key(accountId) {
        val session = remember { object : androidx.lifecycle.ViewModelStoreOwner {
            override val viewModelStore = ViewModelStore()
        } }
        DisposableEffect(session) {
            onDispose { session.viewModelStore.clear() }
        }
        val model: QuickiesViewModel = viewModel(
            viewModelStoreOwner = session,
            factory = viewModelFactory {
                initializer {
                    QuickiesViewModel(
                        repository = QuickiesRepository(context.applicationContext),
                        isAuthenticated = accountId != null
                    )
                }
            }
        )
        LaunchedEffect(sharedArticle) {
            if (sharedArticle != null) {
                model.openSharedStory(sharedArticle)
                onLinkHandled()
            }
        }
        QuickiesAppShell(viewModel = model)
    }
}
