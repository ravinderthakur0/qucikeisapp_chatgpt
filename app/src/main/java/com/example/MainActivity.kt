package com.example

import android.graphics.Color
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
import android.widget.Toast
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.credentials.CredentialManager
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.example.data.repository.QuickiesRepository
import com.example.firebase.configureAppCheck
import com.example.firebase.signOutUser
import com.example.firebase.onGoogleSignInClicked
import com.example.ui.screens.QuickiesAppShell
import com.example.ui.theme.QuickiesTheme
import com.example.ui.viewmodel.QuickiesViewModel
import com.google.firebase.Firebase
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.auth

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // STEP 1: Configure Firebase App Check with launch intent BEFORE setContent, ViewModels, or Firebase ops
        configureAppCheck(this, intent)

        // Always-dark top & bottom system chrome matching #111315
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(Color.TRANSPARENT)
        )

        setContent {
            QuickiesTheme {
                QuickiesRoot()
            }
        }
    }
}

@Composable
private fun QuickiesRoot() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val credentialManager = remember(context) { CredentialManager.create(context) }

    val firebaseAuth = remember { runCatching { Firebase.auth }.getOrNull() }
    var currentUser by remember { mutableStateOf(firebaseAuth?.currentUser) }

    DisposableEffect(firebaseAuth) {
        if (firebaseAuth == null) return@DisposableEffect onDispose {}
        val listener = FirebaseAuth.AuthStateListener { currentUser = it.currentUser }
        firebaseAuth.addAuthStateListener(listener)
        onDispose { firebaseAuth.removeAuthStateListener(listener) }
    }

    val accountId = currentUser?.takeUnless { it.isAnonymous }?.uid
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
        QuickiesAppShell(
            viewModel = model,
            onSignOut = { signOutUser(credentialManager, scope) },
            onRequestSignIn = {
                onGoogleSignInClicked(
                    context, credentialManager, {},
                    { Toast.makeText(context, it, Toast.LENGTH_SHORT).show() }, scope
                )
            }
        )
    }
}
