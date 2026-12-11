package local.curated.phone

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Link
import androidx.compose.material.icons.filled.Movie
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider

// Sharing a video. A long video (all YouTube's, named by its video ID) asks first: its YouTube link, which opens our
// own sheet that copies the link (optionally starting where you are, YouTube's &t=), or the video file, through the
// system share sheet. Short videos share the file straight away, as before. Matches the iOS app's VideoShare.swift.

/** The long video on YouTube. Null for short videos, and for an ID that isn't YouTube's 11 characters. */
val Video.youTubeUrl: String?
    get() {
        if (form != VideoForm.LONG || id.length != 11 || !id.all { it.isLetterOrDigit() || it == '-' || it == '_' }) return null
        return "https://www.youtube.com/watch?v=$id"
    }

/** A YouTube link being shared, with where the video was when Share was tapped (whole seconds), for Start At. */
private data class YouTubeLinkShare(val video: Video, val url: String, val startSeconds: Long?) {
    /** The link, starting at [startSeconds] when [startingThere]: YouTube's `&t=<seconds>s`. */
    fun link(startingThere: Boolean): String =
        if (startingThere && startSeconds != null) "$url&t=${startSeconds}s" else url
}

/**
 * A Share button for [video]: [button] draws it and gets what a tap does. A long YouTube video drops down a menu
 * (YouTube link or Video file); anything else goes straight to the system share sheet with the file.
 */
@Composable
fun VideoShareButton(video: Video, button: @Composable (onClick: () -> Unit) -> Unit) {
    val context = LocalContext.current
    var choosing by remember { mutableStateOf(false) }
    var linkShare by remember { mutableStateOf<YouTubeLinkShare?>(null) }
    val url = video.youTubeUrl
    Box {
        button { if (url == null) shareFile(context, video) else choosing = true }
        if (url != null) {
            DropdownMenu(expanded = choosing, onDismissRequest = { choosing = false }) {
                DropdownMenuItem(
                    text = { Text("YouTube link") },
                    leadingIcon = { Icon(Icons.Filled.Link, null) },
                    onClick = {
                        choosing = false
                        // Where it is now if it's the one playing, or else where it was left off.
                        val playback = context.curated.playback
                        val seconds = if (playback.current?.id == video.id) playback.player.currentPosition / 1000.0
                            else context.curated.state.resumePosition(video)
                        linkShare = YouTubeLinkShare(video, url, seconds?.takeIf { it >= 1 }?.toLong())
                    },
                )
                DropdownMenuItem(
                    text = { Text("Video file") },
                    leadingIcon = { Icon(Icons.Filled.Movie, null) },
                    onClick = { choosing = false; shareFile(context, video) },
                )
            }
        }
    }
    linkShare?.let { YouTubeLinkSheet(it) { linkShare = null } }
}

/** The system share sheet with the video file. */
fun shareFile(context: Context, video: Video) {
    val file = context.curated.state.store.videoFile(video)
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    val intent = Intent(Intent.ACTION_SEND)
        .setType(if (video.fileExtension == "mov") "video/quicktime" else "video/mp4")
        .putExtra(Intent.EXTRA_STREAM, uri)
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    context.startActivity(Intent.createChooser(intent, null))
}

/** The YouTube link's own share sheet: the link is copied as it opens, and Start at copies it again from there. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun YouTubeLinkSheet(share: YouTubeLinkShare, onDismiss: () -> Unit) {
    val context = LocalContext.current
    var startingThere by remember { mutableStateOf(false) }
    val link = share.link(startingThere)
    val haptics = LocalHapticFeedback.current
    val pop = remember { Animatable(1f) }
    var copiedBefore by remember { mutableStateOf(false) }
    LaunchedEffect(link) {
        val clipboard = context.getSystemService(ClipboardManager::class.java)
        clipboard.setPrimaryClip(ClipData.newPlainText("YouTube link", link))
        // A fresh copy: a tick, and the check pops (the first copy as the sheet opens only pops).
        if (copiedBefore) haptics.performHapticFeedback(HapticFeedbackType.Confirm)
        copiedBefore = true
        pop.snapTo(1.35f)
        pop.animateTo(1f, spring(dampingRatio = Spring.DampingRatioMediumBouncy))
    }
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = 24.dp).padding(bottom = 16.dp).navigationBarsPadding(),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Text("Share YouTube link", style = MaterialTheme.typography.titleLarge)
            // Says which link is on the clipboard, and the check pops on every copy so a new copy shows.
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Filled.CheckCircle, null, tint = Color(0xFF34C759), modifier = Modifier.scale(pop.value))
                AnimatedContent(startingThere, label = "copied") { withTime ->
                    Text(if (withTime) "Link copied with timestamp" else "Link copied",
                         style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                }
            }
            Text(
                share.video.title.ifEmpty { share.video.caption }, style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2, overflow = TextOverflow.Ellipsis,
            )
            SelectionContainer {
                Text(
                    link, fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodyMedium,
                    modifier = Modifier.fillMaxWidth()
                        .background(MaterialTheme.colorScheme.surfaceContainerHighest, RoundedCornerShape(12.dp))
                        .padding(12.dp),
                )
            }
            share.startSeconds?.let { seconds ->
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text("Start at ${formatClock(seconds.toDouble())}", style = MaterialTheme.typography.bodyLarge)
                        Text("The link opens the video from here", style = MaterialTheme.typography.bodySmall,
                             color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    Switch(checked = startingThere, onCheckedChange = { startingThere = it })
                }
            }
            TextButton(onClick = onDismiss, modifier = Modifier.align(Alignment.End)) { Text("Done") }
        }
    }
}
