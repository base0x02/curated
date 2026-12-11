package local.curated.phone

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Snooze
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

// See Less and Snooze, as on the Mac and iPhone: See Less keeps about one video per day window (the most viewed), and
// Snooze stops a creator's downloads for a while. Picked here, sent to the Mac at the next sync (tried quietly at once).

val SnoozeIndigo = Color(0xFF5856D6)
val SeeLessGreen = Color(0xFF34C759)

/** The badge on a creator's avatar while they're snoozed (Zzz) or seen less of (a turtle). */
@Composable
fun CreatorBreakBadge(username: String, size: Dp, modifier: Modifier = Modifier) {
    val state = LocalContext.current.curated.state.breakState(username)
    if (!state.snoozed && !state.seeLess) return
    val badge = maxOf(14.dp, size * 0.42f)
    Box(
        modifier.offset(badge * 0.2f, badge * 0.15f).size(badge)
            .background(if (state.snoozed) SnoozeIndigo else SeeLessGreen, CircleShape)
            .border(maxOf(1.dp, badge / 10), MaterialTheme.colorScheme.surface, CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        if (state.snoozed) Icon(Icons.Filled.Snooze, "Snoozed", Modifier.size(badge * 0.6f), tint = Color.White)
        else TurtleGlyph(Modifier.size(badge * 0.62f), Color.White)
    }
}

/** A turtle, for See Less (Material has none; the Mac and iPhone use SF Symbols' tortoise). */
@Composable
fun TurtleGlyph(modifier: Modifier = Modifier, color: Color = MaterialTheme.colorScheme.onSurface) {
    Canvas(modifier) {
        val w = size.width
        val h = size.height
        // Shell: a dome over the middle.
        val shell = Path().apply {
            moveTo(w * 0.12f, h * 0.68f)
            cubicTo(w * 0.14f, h * 0.2f, w * 0.72f, h * 0.2f, w * 0.76f, h * 0.68f)
            close()
        }
        drawPath(shell, color)
        // Head, out in front.
        drawCircle(color, radius = w * 0.11f, center = Offset(w * 0.86f, h * 0.56f))
        // Feet.
        val foot = Size(w * 0.13f, h * 0.16f)
        drawRect(color, topLeft = Offset(w * 0.2f, h * 0.66f), size = foot)
        drawRect(color, topLeft = Offset(w * 0.56f, h * 0.66f), size = foot)
    }
}

/** Settings → Sync → See Less / Snooze: pick a creator, then See Less or Snooze, after a question. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CreatorBreaksScreen(onBack: () -> Unit) {
    val state = LocalContext.current.curated.state
    var picked by remember { mutableStateOf<Creator?>(null) }
    var search by remember { mutableStateOf("") }
    BackHandler(onBack = onBack)
    val creators = state.breakableCreators.filter {
        search.isEmpty() || it.displayName.contains(search, ignoreCase = true) || it.handle.contains(search, ignoreCase = true)
    }
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("See Less / Snooze") },
                navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") } },
            )
        },
    ) { padding ->
        LazyColumn(Modifier.padding(padding).fillMaxSize(), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            item {
                Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                        search, { search = it }, Modifier.fillMaxWidth(), singleLine = true,
                        placeholder = { Text("Creators") }, leadingIcon = { Icon(Icons.Filled.Search, null) },
                    )
                    if (!state.macHasCreatorBreaks) {
                        Text(
                            "Sync once with Curated 2.4 on your Mac to see who's snoozed. Choices made now are sent then.",
                            style = MaterialTheme.typography.bodySmall,
                        )
                    }
                }
            }
            if (state.breakableCreators.isEmpty()) {
                item {
                    Text(
                        "No creators yet. Sync with your Mac to see its creators here.",
                        Modifier.padding(32.dp).fillMaxWidth(), style = MaterialTheme.typography.bodyMedium,
                    )
                }
            }
            items(creators, key = { it.username }) { creator -> BreakRow(creator) { picked = creator } }
            item {
                Text(
                    "See Less downloads only a creator's most-viewed new video from each of their download windows. " +
                        "Snooze stops downloading them for ${state.snoozeDays} days. Your Mac gets these at the next sync.",
                    Modifier.padding(16.dp), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.7f),
                )
            }
        }
    }
    picked?.let { creator ->
        val current = state.breakState(creator.username)
        AlertDialog(
            onDismissRequest = { picked = null },
            title = { Text("See less of ${creator.displayName}, or snooze them?") },
            text = {
                Text(
                    "See Less downloads only their most-viewed new video from each ${creator.days}-day window. " +
                        "Snooze downloads nothing of theirs for ${state.snoozeDays} days. Videos already here stay.",
                )
            },
            confirmButton = {
                Column(horizontalAlignment = Alignment.End) {
                    TextButton(onClick = { state.setBreak(creator.username, seeLess = !current.seeLess); picked = null }) {
                        Text(if (current.seeLess) "See More Again" else "See Less")
                    }
                    TextButton(onClick = { state.setBreak(creator.username, snoozed = !current.snoozed); picked = null }) {
                        Text(if (current.snoozed) "Wake Up" else "Snooze for ${state.snoozeDays} Days")
                    }
                    TextButton(onClick = { picked = null }) { Text("Cancel") }
                }
            },
        )
    }
}

@Composable
private fun BreakRow(creator: Creator, onClick: () -> Unit) {
    val state = LocalContext.current.curated.state.breakState(creator.username)
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Avatar(null, creator.username, 40.dp)
        Column(Modifier.weight(1f)) {
            Text(creator.displayName, maxLines = 1, overflow = TextOverflow.Ellipsis)
            status(state)?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.7f))
            }
        }
        if (state.waiting) {
            Icon(Icons.Filled.History, "Next sync", tint = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.6f))
        } else {
            Spacer(Modifier.size(24.dp))
        }
    }
}

private val snoozeDate = DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)

private fun status(state: CreatorBreakState): String? = buildList {
    when {
        state.snoozePending -> add("Snoozed at the next sync")
        state.snoozed && state.snoozedUntil != null ->
            add("Snoozed until ${snoozeDate.format(state.snoozedUntil.atZone(ZoneId.systemDefault()))}")
    }
    if (state.seeLess) add("See Less")
}.takeIf { it.isNotEmpty() }?.joinToString(" · ")
