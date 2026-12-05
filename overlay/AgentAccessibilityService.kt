package com.example.agentx_hands

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.Intent
import android.graphics.Path
import android.graphics.Rect
import android.os.Bundle
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import org.json.JSONArray
import org.json.JSONObject

class AgentAccessibilityService : AccessibilityService() {

    companion object {
        @Volatile
        var instance: AgentAccessibilityService? = null
            private set
        private const val MAX_NODES = 220
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onInterrupt() {}

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}

    private fun collect(node: AccessibilityNodeInfo?, out: MutableList<AccessibilityNodeInfo>, depth: Int) {
        if (node == null || out.size >= MAX_NODES || depth > 40) return
        out.add(node)
        for (i in 0 until node.childCount) {
            collect(node.getChild(i), out, depth + 1)
        }
    }

    private fun nodes(): MutableList<AccessibilityNodeInfo> {
        val out = mutableListOf<AccessibilityNodeInfo>()
        collect(rootInActiveWindow, out, 0)
        return out
    }

    fun screenJson(): String {
        val list = nodes()
        val arr = JSONArray()
        for ((idx, n) in list.withIndex()) {
            val r = Rect()
            n.getBoundsInScreen(r)
            if (r.width() <= 0 || r.height() <= 0) continue
            val o = JSONObject()
            o.put("i", idx)
            o.put("cls", n.className?.toString()?.substringAfterLast('.') ?: "")
            val text = n.text?.toString()?.trim() ?: ""
            val desc = n.contentDescription?.toString()?.trim() ?: ""
            if (text.isNotEmpty()) o.put("text", text.take(90))
            if (desc.isNotEmpty()) o.put("desc", desc.take(90))
            if (n.isClickable) o.put("click", true)
            if (n.isEditable) o.put("edit", true)
            if (n.isScrollable) o.put("scroll", true)
            if (n.isPassword) o.put("pw", true)
            o.put("b", "${r.left},${r.top},${r.right},${r.bottom}")
            arr.put(o)
        }
        val top = JSONObject()
        top.put("package", rootInActiveWindow?.packageName?.toString() ?: "")
        top.put("nodes", arr)
        return top.toString()
    }

    private fun nodeAt(index: Int): AccessibilityNodeInfo? {
        val list = nodes()
        if (index < 0 || index >= list.size) return null
        return list[index]
    }

    fun perform(actionJson: String): Boolean {
        val a = JSONObject(actionJson)
        return when (a.optString("type")) {
            "tap" -> tap(a.optInt("index", -1))
            "type" -> typeText(a.optInt("index", -1), a.optString("text", ""))
            "swipe" -> swipe(a.optString("direction", "up"))
            "scroll" -> scroll(a.optInt("index", -1), a.optString("direction", "down"))
            "back" -> performGlobalAction(GLOBAL_ACTION_BACK)
            "home" -> performGlobalAction(GLOBAL_ACTION_HOME)
            "recents" -> performGlobalAction(GLOBAL_ACTION_RECENTS)
            "open_app" -> openApp(a.optString("package", ""), a.optString("app_name", ""))
            "wait" -> true
            else -> false
        }
    }

    private fun tap(index: Int): Boolean {
        val n = nodeAt(index) ?: return false
        if (n.isClickable && n.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return true
        var p = n.parent
        while (p != null) {
            if (p.isClickable && p.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return true
            p = p.parent
        }
        val r = Rect()
        n.getBoundsInScreen(r)
        if (r.width() <= 0 || r.height() <= 0) return false
        return tapAt(r.centerX().toFloat(), r.centerY().toFloat())
    }

    private fun tapAt(x: Float, y: Float): Boolean {
        val path = Path()
        path.moveTo(x, y)
        val stroke = GestureDescription.StrokeDescription(path, 0, 60)
        val gesture = GestureDescription.Builder().addStroke(stroke).build()
        return dispatchGesture(gesture, null, null)
    }

    private fun typeText(index: Int, text: String): Boolean {
        val n = nodeAt(index) ?: return false
        if (n.isPassword) return false
        val target = if (n.isEditable) n else {
            var found: AccessibilityNodeInfo? = null
            var p = n.parent
            while (p != null) {
                if (p.isEditable) {
                    found = p
                    break
                }
                p = p.parent
            }
            found
        } ?: return false
        if (target.isPassword) return false
        val args = Bundle()
        args.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text)
        return target.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
    }

    private fun swipe(direction: String): Boolean {
        val dm = resources.displayMetrics
        val w = dm.widthPixels.toFloat()
        val h = dm.heightPixels.toFloat()
        val cx = w / 2f
        val cy = h / 2f
        val path = Path()
        when (direction) {
            "up" -> {
                path.moveTo(cx, h * 0.72f)
                path.lineTo(cx, h * 0.28f)
            }
            "down" -> {
                path.moveTo(cx, h * 0.28f)
                path.lineTo(cx, h * 0.72f)
            }
            "left" -> {
                path.moveTo(w * 0.82f, cy)
                path.lineTo(w * 0.18f, cy)
            }
            else -> {
                path.moveTo(w * 0.18f, cy)
                path.lineTo(w * 0.82f, cy)
            }
        }
        val stroke = GestureDescription.StrokeDescription(path, 0, 320)
        val gesture = GestureDescription.Builder().addStroke(stroke).build()
        return dispatchGesture(gesture, null, null)
    }

    private fun scroll(index: Int, direction: String): Boolean {
        val n = nodeAt(index)
        if (n != null && n.isScrollable) {
            val forward = direction != "up"
            val act = if (forward) AccessibilityNodeInfo.ACTION_SCROLL_FORWARD else AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD
            if (n.performAction(act)) return true
        }
        return swipe(if (direction == "up") "down" else "up")
    }

    private fun openApp(pkg: String, name: String): Boolean {
        val pm = packageManager
        var target = pkg
        if (target.isEmpty() && name.isNotEmpty()) {
            val query = name.trim()
            val match = pm.getInstalledApplications(0).firstOrNull {
                pm.getApplicationLabel(it).toString().contains(query, true)
            }
            if (match != null) target = match.packageName
        }
        if (target.isEmpty()) return false
        val intent = pm.getLaunchIntentForPackage(target) ?: return false
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(intent)
        return true
    }
}
