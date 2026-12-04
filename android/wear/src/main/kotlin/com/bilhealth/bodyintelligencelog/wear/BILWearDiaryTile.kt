package com.bilhealth.bodyintelligencelog.wear

import android.content.ComponentName
import androidx.wear.protolayout.ActionBuilders.launchAction
import androidx.wear.protolayout.DimensionBuilders.expand
import androidx.wear.protolayout.TimelineBuilders.Timeline
import androidx.wear.protolayout.material3.MaterialScope
import androidx.wear.protolayout.material3.button
import androidx.wear.protolayout.material3.primaryLayout
import androidx.wear.protolayout.material3.text
import androidx.wear.protolayout.modifiers.LayoutModifier
import androidx.wear.protolayout.modifiers.clickable
import androidx.wear.protolayout.modifiers.contentDescription
import androidx.wear.protolayout.types.layoutString
import androidx.wear.tiles.Material3TileService
import androidx.wear.tiles.RequestBuilders.TileRequest
import androidx.wear.tiles.TileBuilders.Tile

class BILWearDiaryTile : Material3TileService() {
    override suspend fun MaterialScope.tileResponse(requestParams: TileRequest): Tile {
        val label = getString(R.string.bil_wear_open_diary)
        val activity = ComponentName(this@BILWearDiaryTile, BILWearDiaryActivity::class.java)
        val layout = primaryLayout(
            mainSlot = {
                button(
                    onClick = clickable(action = launchAction(activity), id = "open_diary"),
                    modifier = LayoutModifier.contentDescription(label),
                    width = expand(),
                    labelContent = { text(label.layoutString, maxLines = 2) },
                )
            },
        )
        return Tile.Builder().setTileTimeline(Timeline.fromLayoutElement(layout)).build()
    }
}
