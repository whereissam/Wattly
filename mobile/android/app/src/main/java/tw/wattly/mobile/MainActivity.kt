package tw.wattly.mobile

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import tw.wattly.mobile.ui.AboutScreen
import tw.wattly.mobile.ui.CablesScreen
import tw.wattly.mobile.ui.ChargeViewModel
import tw.wattly.mobile.ui.LiveScreen
import tw.wattly.mobile.ui.WattlyColors
import tw.wattly.mobile.ui.WattlyTheme

class MainActivity : ComponentActivity() {
    private val vm: ChargeViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            WattlyTheme {
                val state by vm.state.collectAsStateWithLifecycle()
                var tab by rememberSaveable { mutableIntStateOf(0) }
                Scaffold(
                    containerColor = WattlyColors.bg,
                    bottomBar = {
                        NavigationBar(containerColor = WattlyColors.card) {
                            val colors = NavigationBarItemDefaults.colors(
                                selectedIconColor = WattlyColors.bg, indicatorColor = WattlyColors.lime,
                                selectedTextColor = WattlyColors.text, unselectedIconColor = WattlyColors.dim,
                                unselectedTextColor = WattlyColors.dim)
                            listOf(
                                Triple(R.string.tab_live, R.drawable.ic_bolt, 0),
                                Triple(R.string.tab_cables, R.drawable.ic_cable, 1),
                                Triple(R.string.tab_about, R.drawable.ic_info, 2),
                            ).forEach { (label, icon, idx) ->
                                NavigationBarItem(selected = tab == idx, onClick = { tab = idx },
                                    icon = { Icon(painterResource(icon), null) }, label = { Text(stringResource(label)) }, colors = colors)
                            }
                        }
                    },
                ) { padding ->
                    val m = Modifier.padding(padding)
                    when (tab) {
                        0 -> LiveScreen(state, m)
                        1 -> CablesScreen(state, vm::startCableTest, vm::cancelCableTest, vm::deleteCable, m)
                        else -> AboutScreen(m)
                    }
                }
            }
        }
    }

    override fun onStart() { super.onStart(); vm.start() }
    override fun onStop() { vm.stop(); super.onStop() }
}
