package com.qimma.education

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.media.AudioAttributes
import android.media.MediaPlayer
import androidx.core.app.NotificationCompat

class NovelPlaybackForegroundService : Service() {
    private var currentTitle: String = "Audio"
    companion object {
        const val CHANNEL_ID = "novel_audio_playback"
        const val NOTIFICATION_ID = 7302
        const val ACTION_START = "novel.playback.start"
        const val ACTION_STOP = "novel.playback.stop"
        const val EXTRA_TITLE = "novel_title"
        const val ACTION_PLAY_URL = "novel.playback.play_url"
        const val ACTION_TOGGLE = "novel.playback.toggle"
        const val EXTRA_URL = "audio_url"
        const val EXTRA_POSITION = "position_ms"
        const val EXTRA_REQUESTED_AT = "requested_at_ms"
        const val EXTRA_MEDIA_ID = "media_id"
        @Volatile var activePlayer: MediaPlayer? = null
        @Volatile var activePrepared: Boolean = false
        @Volatile var activeMediaId: String? = null
        @Volatile var lastMediaId: String? = null
        @Volatile var lastPosition: Int = 0
        val activePosition: Int get() = try { activePlayer?.currentPosition ?: lastPosition } catch (_: Exception) { lastPosition }
    }

    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "تشغيل الصوت",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "إشعار تشغيل الصوت في الخلفية"
                setSound(null, null)
                enableVibration(false)
            }
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(channel)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_TOGGLE -> {
                if (activePlayer?.isPlaying == true) {
                    try { activePlayer?.pause() } catch (_: Exception) {}
                } else {
                    try { activePlayer?.start() } catch (_: Exception) {}
                }
                getSystemService(NotificationManager::class.java)
                    .notify(NOTIFICATION_ID, buildNotification(currentTitle))
            }
            ACTION_STOP -> {
                releasePlayer()
                activeMediaId = null
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
            ACTION_PLAY_URL -> {
                currentTitle = intent?.getStringExtra(EXTRA_TITLE) ?: "Audio"
                startForeground(NOTIFICATION_ID, buildNotification(intent?.getStringExtra(EXTRA_TITLE) ?: "صوت"))
                val mediaId = intent?.getStringExtra(EXTRA_MEDIA_ID)
                val requestedPosition = intent?.getIntExtra(EXTRA_POSITION, 0) ?: 0
                val requestedAt = intent?.getLongExtra(EXTRA_REQUESTED_AT, System.currentTimeMillis())
                    ?: System.currentTimeMillis()
                val existingPlayer = activePlayer
                if (existingPlayer != null && activePrepared && activeMediaId == mediaId) {
                    try {
                        val elapsed = (System.currentTimeMillis() - requestedAt).coerceAtLeast(0L)
                        existingPlayer.seekTo((requestedPosition + elapsed).coerceAtMost(Int.MAX_VALUE.toLong()).toInt())
                        existingPlayer.start()
                        getSystemService(NotificationManager::class.java)
                            .notify(NOTIFICATION_ID, buildNotification(currentTitle))
                        MainActivity.completePlaybackHandoff()
                    } catch (error: Exception) {
                        MainActivity.failPlaybackHandoff(error.message ?: "Could not start prepared audio")
                    }
                    return START_NOT_STICKY
                }
                releasePlayer()
                activeMediaId = mediaId
                val url = intent?.getStringExtra(EXTRA_URL)
                if (!url.isNullOrBlank()) {
                    try {
                        val player = MediaPlayer().apply {
                            setAudioAttributes(AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_MEDIA)
                                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                            setDataSource(url)
                            setWakeMode(applicationContext, android.os.PowerManager.PARTIAL_WAKE_LOCK)
                            setOnPreparedListener {
                                activePrepared = true
                                val elapsed = (System.currentTimeMillis() - requestedAt).coerceAtLeast(0L)
                                it.seekTo((requestedPosition + elapsed).coerceAtMost(Int.MAX_VALUE.toLong()).toInt())
                                it.start()
                                currentTitle = intent?.getStringExtra(EXTRA_TITLE) ?: "Audio"
                                getSystemService(NotificationManager::class.java)
                                    .notify(NOTIFICATION_ID, buildNotification(currentTitle))
                                MainActivity.completePlaybackHandoff()
                            }
                            setOnCompletionListener { releasePlayer(); stopSelf() }
                            setOnErrorListener { _, what, extra ->
                                MainActivity.failPlaybackHandoff("MediaPlayer error $what/$extra")
                                releasePlayer()
                                stopSelf()
                                true
                            }
                            prepareAsync()
                        }
                        activePlayer = player
                    } catch (error: Exception) {
                        MainActivity.failPlaybackHandoff(error.message ?: "Could not prepare audio")
                        releasePlayer()
                        stopSelf()
                    }
                }
            }
            else -> {
                releasePlayer()
                startForeground(
                NOTIFICATION_ID,
                buildNotification(intent?.getStringExtra(EXTRA_TITLE) ?: "رواية")
            )
            }
        }
        return START_NOT_STICKY
    }

    private fun releasePlayer() {
        activePrepared = false
        activePlayer?.let {
            try {
                lastPosition = it.currentPosition
                activeMediaId?.let { mediaId -> lastMediaId = mediaId }
                it.release()
            } catch (_: Exception) {}
        }
        activePlayer = null
    }

    override fun onDestroy() {
        releasePlayer()
        super.onDestroy()
    }

    private fun buildNotification(title: String) =
        NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(
                if (title == "أصوات خلفية للمذاكرة")
                    "أصوات الخلفية تعمل"
                else
                    "جاري تشغيل الصوت"
            )
            .setContentText(title)
            .setCategory(NotificationCompat.CATEGORY_TRANSPORT)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .addAction(
                NotificationCompat.Action.Builder(
                    if (activePlayer?.isPlaying == true)
                        android.R.drawable.ic_media_pause
                    else
                        android.R.drawable.ic_media_play,
                    if (activePlayer?.isPlaying == true) "Pause" else "Resume",
                    PendingIntent.getService(
                        this,
                        NOTIFICATION_ID + 1,
                        Intent(this, NovelPlaybackForegroundService::class.java).apply {
                            action = ACTION_TOGGLE
                        },
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                ).build()
            )
            .addAction(
                NotificationCompat.Action.Builder(
                    android.R.drawable.ic_menu_close_clear_cancel,
                    "Stop",
                    PendingIntent.getService(
                        this,
                        NOTIFICATION_ID + 2,
                        Intent(this, NovelPlaybackForegroundService::class.java).apply {
                            action = ACTION_STOP
                        },
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                ).build()
            )
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setContentIntent(
                PendingIntent.getActivity(
                    this,
                    NOTIFICATION_ID,
                    Intent(this, MainActivity::class.java).apply {
                        flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP
                    },
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            )
            .build()

    override fun onBind(intent: Intent?): IBinder? = null
}
