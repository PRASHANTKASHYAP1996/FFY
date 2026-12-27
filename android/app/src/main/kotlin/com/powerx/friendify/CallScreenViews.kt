package com.powerx.friendify

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.roundToInt

/**
 * The two call screens Android draws itself, so they are on screen at once
 * instead of waiting for Flutter to load: the ring, and "Connecting…".
 */
object CallScreenViews {
    private val RING_BACKGROUND = Color.parseColor("#0F5A4B")
    private val AVATAR = Color.parseColor("#2C7565")
    private val SOFT_TEXT = Color.parseColor("#BFE6D9")
    private val ACCEPT = Color.parseColor("#2FA37C")
    private val DECLINE = Color.parseColor("#C0392B")
    private val END_CALL = Color.parseColor("#C8363B")
    private val JADE_INK = Color.parseColor("#0F6B58")

    fun ring(
        context: Context,
        callerName: String,
        onAccept: () -> Unit,
        onDecline: () -> Unit
    ): View {
        val root = column(context).apply {
            setBackgroundColor(RING_BACKGROUND)
            padWithSystemBars(24, 56, 24, 48)
        }
        root.addView(text(context, "Friendify voice call", 15f, SOFT_TEXT))
        root.addView(
            initial(context, callerName, 128, AVATAR, Color.WHITE, 50f),
            sized(context, 128, 128, top = 36)
        )
        root.addView(
            text(context, callerName, 28f, Color.WHITE, bold = true),
            wide(context, top = 20)
        )
        root.addView(text(context, "is calling you", 16f, SOFT_TEXT), wide(context, top = 6))
        root.addView(View(context), LinearLayout.LayoutParams(0, 0, 1f))

        val buttons = LinearLayout(context).apply { orientation = LinearLayout.HORIZONTAL }
        buttons.addView(
            roundButton(context, "Decline", DECLINE, 135f, onDecline),
            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        )
        buttons.addView(
            roundButton(context, "Accept", ACCEPT, 0f, onAccept),
            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        )
        root.addView(buttons, wide(context, top = 24))
        return root
    }

    /** Matches lib/screens/call_connecting_screen.dart, which replaces it. */
    fun connecting(context: Context, callerName: String, onEnd: (() -> Unit)?): View {
        val root = column(context).apply {
            background = GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                intArrayOf(
                    Color.parseColor("#0A3A31"),
                    Color.parseColor("#0F5446"),
                    Color.parseColor("#16715F")
                )
            )
            // Nothing underneath may be tapped through this screen.
            isClickable = true
            padWithSystemBars(20, 0, 20, 16)
        }
        root.addView(
            text(context, "Voice call", 18f, Color.WHITE, bold = true),
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(context, 56))
        )
        val name = callerName.trim()
        root.addView(
            initial(context, name.ifEmpty { "F" }, 148, Color.parseColor("#EAF3F0"), JADE_INK, 54f),
            sized(context, 148, 148, top = 12)
        )
        root.addView(
            text(context, name.ifEmpty { "Friendify call" }, 24f, Color.WHITE, bold = true),
            wide(context, top = 18)
        )
        val status = text(context, "Connecting…", 14f, Color.parseColor("#DBFFFFFF"))
        root.addView(status, wide(context, top = 8))
        root.addView(View(context), LinearLayout.LayoutParams(0, 0, 1f))
        if (onEnd != null) {
            val end = text(context, "End call", 16f, Color.WHITE, bold = true).apply {
                background = pill(END_CALL, dp(context, 28).toFloat())
                contentDescription = "End call"
                setOnClickListener {
                    isEnabled = false
                    alpha = 0.6f
                    status.text = "Ending call…"
                    onEnd()
                }
            }
            root.addView(
                end,
                LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(context, 56))
                    .apply { bottomMargin = dp(context, 52) }
            )
        }
        return root
    }

    private fun column(context: Context) = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER_HORIZONTAL
        layoutParams = FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT
        )
    }

    private fun roundButton(
        context: Context,
        label: String,
        color: Int,
        iconRotation: Float,
        onTap: () -> Unit
    ): View {
        val box = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        val icon = ImageView(context).apply {
            setImageResource(R.drawable.ic_call_white)
            rotation = iconRotation
        }
        val circle = FrameLayout(context).apply {
            background = pill(color, dp(context, 38).toFloat())
            contentDescription = label
            isFocusable = true
            addView(
                icon,
                FrameLayout.LayoutParams(dp(context, 34), dp(context, 34), Gravity.CENTER)
            )
            setOnClickListener {
                // One answer per ring, even with a quick double tap.
                if (isEnabled) {
                    isEnabled = false
                    onTap()
                }
            }
        }
        box.addView(circle, LinearLayout.LayoutParams(dp(context, 76), dp(context, 76)))
        box.addView(
            text(context, label, 15f, Color.WHITE).apply {
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            },
            wide(context, top = 10)
        )
        return box
    }

    private fun initial(
        context: Context,
        name: String,
        sizeDp: Int,
        background: Int,
        color: Int,
        textSp: Float
    ): TextView {
        val safe = name.trim()
        val first = if (safe.isEmpty()) {
            "F"
        } else {
            // Whole characters, so names starting with an emoji still show.
            safe.substring(0, safe.offsetByCodePoints(0, 1)).uppercase()
        }
        return text(context, first, textSp, color, bold = true).apply {
            this.background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(background)
                setSize(dp(context, sizeDp), dp(context, sizeDp))
            }
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
    }

    private fun text(
        context: Context,
        value: String,
        sp: Float,
        color: Int,
        bold: Boolean = false
    ) = TextView(context).apply {
        text = value
        textSize = sp
        setTextColor(color)
        gravity = Gravity.CENTER
        maxLines = 1
        ellipsize = TextUtils.TruncateAt.END
        if (bold) typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
    }

    private fun pill(color: Int, radius: Float): RippleDrawable {
        val shape = GradientDrawable().apply {
            setColor(color)
            cornerRadius = radius
        }
        return RippleDrawable(
            ColorStateList.valueOf(Color.parseColor("#40FFFFFF")),
            shape,
            null
        )
    }

    private fun wide(context: Context, top: Int) = LinearLayout.LayoutParams(
        ViewGroup.LayoutParams.MATCH_PARENT,
        ViewGroup.LayoutParams.WRAP_CONTENT
    ).apply { topMargin = dp(context, top) }

    private fun sized(context: Context, width: Int, height: Int, top: Int) =
        LinearLayout.LayoutParams(dp(context, width), dp(context, height))
            .apply { topMargin = dp(context, top) }

    private fun dp(context: Context, value: Int): Int =
        (value * context.resources.displayMetrics.density).roundToInt()

    @Suppress("DEPRECATION")
    private fun View.padWithSystemBars(left: Int, top: Int, right: Int, bottom: Int) {
        val l = dp(context, left)
        val t = dp(context, top)
        val r = dp(context, right)
        val b = dp(context, bottom)
        setPadding(l, t, r, b)
        setOnApplyWindowInsetsListener { view, insets: WindowInsets ->
            view.setPadding(
                l,
                t + insets.systemWindowInsetTop,
                r,
                b + insets.systemWindowInsetBottom
            )
            insets
        }
    }
}
