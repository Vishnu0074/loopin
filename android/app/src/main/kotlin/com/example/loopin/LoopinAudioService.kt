package com.example.loopin

import android.content.Intent
import com.ryanheise.audioservice.AudioService

/**
 * Extends audio_service so removing Loopin from Recents explicitly ends the
 * vendor-specific OriginOS island session without stopping normal playback.
 */
class LoopinAudioService : AudioService() {
    override fun onTaskRemoved(rootIntent: Intent?) {
        OriginIsland.clear(applicationContext)
        super.onTaskRemoved(rootIntent)
    }
}
