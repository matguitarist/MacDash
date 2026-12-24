package com.matguitarist.macdash.panel.ui

import android.content.res.Configuration
import android.text.format.DateUtils
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Circle
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.matguitarist.macdash.panel.R
import com.matguitarist.macdash.panel.data.TaskItem
import com.matguitarist.macdash.panel.data.TasksStats
import java.text.SimpleDateFormat
import java.util.Locale

private val DeadlineColor = Color(0xFFEF9A9A)

/** One of the page's lists. [onComplete] is null for tasks the phone only shows. */
private class TaskListContent(
    val title: String,
    val tasks: List<TaskItem>,
    val more: Int,
    val empty: String,
    val onComplete: ((TaskItem) -> Unit)?,
)

/**
 * The owner's lists in Slipway: Now, In Review and the Inbox. Tap a circle to complete the task on
 * the Mac. Tasks in review are approved in Slipway, beside what the agent says it did.
 */
@Composable
fun TodayScreen(
    tasks: TasksStats?,
    done: Set<String>,
    problemText: (String) -> String,
    onComplete: (TaskItem) -> Unit,
    modifier: Modifier = Modifier,
) {
    Column(modifier.fillMaxSize().padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PageTitle(stringResource(R.string.today_title))
        when {
            tasks == null -> Placeholder(stringResource(R.string.today_needs_agent))
            tasks.problem != null -> Placeholder(problemText(tasks.problem))
            else -> {
                val lists = listOfNotNull(
                    TaskListContent(stringResource(R.string.today_now), tasks.today.filterNot { it.id in done },
                        tasks.todayTotal - tasks.today.size, stringResource(R.string.today_nothing), onComplete),
                    tasks.review?.let {
                        TaskListContent(stringResource(R.string.today_review), it, tasks.reviewTotal - it.size,
                            stringResource(R.string.today_review_empty), onComplete = null)
                    },
                    TaskListContent(stringResource(R.string.today_inbox), tasks.inbox.filterNot { it.id in done },
                        tasks.inboxTotal - tasks.inbox.size, stringResource(R.string.today_inbox_empty), onComplete),
                )
                // An empty list gives its room to the others, unless they're all empty.
                val someFull = lists.any { it.tasks.isNotEmpty() }
                fun share(list: TaskListContent) = if (someFull && list.tasks.isEmpty()) 0.5f else 1f
                // Side by side in landscape; stacked in portrait.
                if (LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE) {
                    Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        lists.forEach { TaskList(it, Modifier.weight(share(it)).fillMaxHeight()) }
                    }
                } else {
                    lists.forEach { TaskList(it, Modifier.fillMaxWidth().weight(share(it))) }
                }
            }
        }
    }
}

@Composable
private fun TaskList(list: TaskListContent, modifier: Modifier) {
    val tasks = list.tasks
    val more = list.more
    Tile(list.title + if (tasks.isEmpty()) "" else " · ${tasks.size + more.coerceAtLeast(0)}", modifier) {
        if (tasks.isEmpty()) {
            Placeholder(list.empty)
        } else {
            LazyColumn {
                items(tasks, key = { it.id }) { TaskRow(it, list.onComplete, Modifier.animateItem()) }
                if (more > 0) {
                    item {
                        Text(stringResource(R.string.today_more, more), style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(12.dp))
                    }
                }
            }
        }
    }
}

@Composable
private fun TaskRow(task: TaskItem, onComplete: ((TaskItem) -> Unit)?, modifier: Modifier) {
    val details = listOfNotNull(task.project, task.heading).joinToString(" · ")
    val deadline = task.deadline?.let { deadlineText(it) }
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        if (onComplete != null) {
            // 48 dp target; TalkBack reads "Complete, <title>".
            IconButton(onClick = { onComplete(task) }) {
                Icon(Icons.Outlined.Circle, contentDescription = stringResource(R.string.today_complete, task.title),
                    tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Spacer(Modifier.width(4.dp))
        }
        Column(Modifier.weight(1f).padding(vertical = if (onComplete == null) 6.dp else 0.dp)) {
            Text(task.title, style = MaterialTheme.typography.bodyLarge, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (details.isNotEmpty() || deadline != null) {
                Row {
                    if (deadline != null) {
                        Text(deadline, style = MaterialTheme.typography.bodySmall, color = DeadlineColor, maxLines = 1)
                        if (details.isNotEmpty()) Spacer(Modifier.width(8.dp))
                    }
                    Text(details, style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
}

/** "Due Dec 5" in the phone's language. */
@Composable
private fun deadlineText(day: String): String? {
    val time = runCatching { SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(day)?.time }.getOrNull() ?: return null
    val date = DateUtils.formatDateTime(LocalContext.current, time,
        DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_ABBREV_MONTH or DateUtils.FORMAT_NO_YEAR)
    return stringResource(R.string.today_due, date)
}
