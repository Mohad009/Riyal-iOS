// Stand-in for the app's activity log, which needs an Android Context: the corpus only
// needs `str`, and writes a string's resource name in place of its text.
package com.alyaqdhan.riyal.core

import com.alyaqdhan.riyal.R

object Verbose {
    fun str(id: Int, vararg args: Any?): String =
        (R.names[id] ?: id.toString()) + args.joinToString("") { "|$it" }
}
