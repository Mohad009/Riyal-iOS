// The parity corpus: Android's own engine reads made-up messages and writes down what it
// made of them, so the Swift port can be held to the same answers (ParityTests).
//
// Compiled against ../Riyal's sources by tools/parity/run.sh; never part of either app.
// Input, one message per line: sender@@hours@@body, the hours counted from BASE and
// "\n" for a line break inside a body. Lines starting with # are comments.

import com.alyaqdhan.riyal.R
import com.alyaqdhan.riyal.data.AccountDiscovery
import com.alyaqdhan.riyal.data.BalanceChain
import com.alyaqdhan.riyal.data.Categorizer
import com.alyaqdhan.riyal.data.Direction
import com.alyaqdhan.riyal.data.ParseNote
import com.alyaqdhan.riyal.data.Skeleton
import com.alyaqdhan.riyal.data.SmsParser
import com.alyaqdhan.riyal.data.TemplateInference
import java.io.File

/** A made-up moment the corpus's hours count from. */
const val BASE = 1_800_000_000_000L

data class Msg(val id: String, val sender: String, val at: Long, val body: String)

fun q(s: String?): String {
    if (s == null) return "null"
    val b = StringBuilder("\"")
    for (c in s) when {
        c == '"' -> b.append("\\\"")
        c == '\\' -> b.append("\\\\")
        c == '\n' -> b.append("\\n")
        c == '\r' -> b.append("\\r")
        c == '\t' -> b.append("\\t")
        c < ' ' -> b.append("\\u%04x".format(c.code))
        else -> b.append(c)
    }
    return b.append('"').toString()
}

fun arr(items: List<String>) = items.joinToString(",", "[", "]")
fun obj(vararg pairs: Pair<String, String>) = pairs.joinToString(",", "{", "}") { q(it.first) + ":" + it.second }

fun note(n: ParseNote): String = obj(
    "id" to q(R.names[n.id] ?: n.id.toString()),
    "args" to arr(n.args.map { a -> if (a is ParseNote) note(a) else q(a?.toString()) }),
)

fun parsed(p: SmsParser.Result.Parsed?): String = if (p == null) "null" else obj(
    "amount" to p.amountMinor.toString(),
    "currency" to q(p.currency),
    "direction" to q(p.direction.name),
    "merchant" to q(p.merchant),
    "confidence" to p.confidence.toString(),
    "trace" to arr(p.trace.map(::note)),
    "balance" to (p.balanceMinor?.toString() ?: "null"),
    "balanceCurrency" to q(p.balanceCurrency),
    "tail" to q(p.accountTail),
    "tailIsCard" to p.tailIsCard.toString(),
    "head" to q(p.accountHead),
    "groups" to (p.accountGroups?.let { g -> arr(g.map(::q)) } ?: "null"),
    "transferHint" to p.transferHint.toString(),
    "selfTransferTo" to q(p.selfTransferTo),
    "bankStamp" to q(p.bankStamp),
)

fun result(r: SmsParser.Result): String = when (r) {
    is SmsParser.Result.Parsed -> obj("kind" to q("parsed"), "parsed" to parsed(r))
    is SmsParser.Result.NeedsReview -> obj(
        "kind" to q("review"),
        "reason" to q(r.reason),
        "trace" to arr(r.trace.map(::note)),
        "amount" to (r.amountMinor?.toString() ?: "null"),
        "currency" to q(r.currency),
        "merchant" to q(r.merchant),
        "words" to arr(r.suggestedWords.map(::q)),
    )
    is SmsParser.Result.Skipped -> obj("kind" to q("skipped"), "note" to note(r.reason))
}

fun main(args: Array<String>) {
    val input = File(args[0]).readLines(Charsets.UTF_8)
    val messages = input.filter { it.isNotBlank() && !it.startsWith("#") }.mapIndexed { i, line ->
        val (sender, hours, body) = line.split("@@", limit = 3)
        Msg("m$i", sender, BASE + hours.toLong() * 3_600_000L, body.replace("\\n", "\n"))
    }
    val parser = SmsParser(Defaults.EXPENSE, Defaults.INCOME, "OMR")
    val results = messages.map { parser.parse(it.body) }
    // A message whose words named no direction still has facts, as the scan reads it.
    val facts = messages.mapIndexed { i, m ->
        when (val r = results[i]) {
            is SmsParser.Result.Parsed -> r
            is SmsParser.Result.NeedsReview -> if (r.amountMinor != null) parser.parseAs(m.body, Direction.EXPENSE) else null
            else -> null
        }
    }

    val perMessage = messages.mapIndexed { i, m ->
        val r = results[i]
        val p = r as? SmsParser.Result.Parsed
        val cat = p?.let { Categorizer.categorize(it.direction, it.merchant, m.body, emptyList(), sender = m.sender) }
        obj(
            "id" to q(m.id),
            "skeleton" to q(Skeleton.of(m.sender, m.body)),
            "choices" to arr(parser.amountChoices(m.body).map { c ->
                arr(listOf(q(c.raw), q(c.currency), c.minor?.toString() ?: "null", c.nearBalance.toString()))
            }),
            "result" to result(r),
            "asOut" to parsed(parser.parseAs(m.body, Direction.EXPENSE)),
            "asIn" to parsed(parser.parseAs(m.body, Direction.INCOME)),
            "reversal" to parsed(parser.reversalOf(m.body)),
            "category" to (cat?.let { arr(listOf(q(it.categoryId), q(it.pattern), note(it.source))) } ?: "null"),
        )
    }

    // ── the whole inbox: balance lines, kinds, accounts and routing ──
    val points = messages.mapIndexedNotNull { i, m ->
        val f = facts[i] ?: return@mapIndexedNotNull null
        val balance = f.balanceMinor ?: return@mapIndexedNotNull null
        val tail = if (f.tailIsCard) null
        else f.accountGroups?.map { it.takeLast(4) }?.distinct()?.sorted()?.joinToString("|") ?: f.accountTail
        BalanceChain.Point(m.id, m.sender, tail, m.at, f.amountMinor, f.currency, balance, f.balanceCurrency ?: f.currency)
    }
    val chains = BalanceChain.chain(points)
    // Lines renumbered by first appearance: which messages share one is the answer.
    val lineNames = HashMap<Int, Int>()
    for (m in messages) chains.lineOf[m.id]?.let { lineNames.getOrPut(it) { lineNames.size } }

    val sightings = messages.mapIndexed { i, m ->
        val p = results[i] as? SmsParser.Result.Parsed
        TemplateInference.Observation(
            key = Skeleton.of(m.sender, m.body), sender = m.sender, messageId = m.id, atMillis = m.at, body = m.body,
            read = p?.direction, proven = chains.directions[m.id], selfTransfer = p?.selfTransferTo != null,
            skipped = results[i] is SmsParser.Result.Skipped, hasAmount = facts[i] != null,
        )
    }
    val templates = TemplateInference.infer(sightings)

    val parsedIdx = messages.indices.filter { results[it] is SmsParser.Result.Parsed }
    val observations = AccountDiscovery.resolveMaskedTails(parsedIdx.map { i ->
        val m = messages[i]
        val f = results[i] as SmsParser.Result.Parsed
        AccountDiscovery.Observation(
            m.sender, f.accountTail, f.balanceCurrency ?: f.currency, f.balanceMinor, m.at,
            if (f.direction == Direction.EXPENSE) -f.amountMinor else f.amountMinor,
            tailIsCard = f.tailIsCard, line = chains.lineOf[m.id],
            head = if (f.tailIsCard) null else f.accountHead, groups = if (f.tailIsCard) null else f.accountGroups,
        )
    })
    val accounts = AccountDiscovery.propose(observations)
    val lineAccounts = AccountDiscovery.lineAccounts(accounts, observations)
    val routes = parsedIdx.mapIndexed { k, i ->
        val m = messages[i]
        val f = results[i] as SmsParser.Result.Parsed
        val tail = observations[k].accountTail ?: f.accountTail
        val id = (if (f.tailIsCard) null else tail?.let { AccountDiscovery.ownerOf(accounts, m.sender, it) })
            ?: chains.lineOf[m.id]?.let { lineAccounts[it] }
            ?: AccountDiscovery.routeTo(accounts, m.sender, tail, tailIsCard = f.tailIsCard)
        q(m.id) + ":" + obj("tail" to q(observations[k].accountTail), "account" to q(id))
    }

    val out = obj(
        "parserVersion" to SmsParser.VERSION.toString(),
        "skeletonVersion" to Skeleton.VERSION.toString(),
        "messages" to arr(perMessage),
        "directions" to messages.mapNotNull { m -> chains.directions[m.id]?.let { q(m.id) + ":" + q(it.name) } }
            .joinToString(",", "{", "}"),
        "lines" to messages.mapNotNull { m -> chains.lineOf[m.id]?.let { q(m.id) + ":" + lineNames[it] } }
            .joinToString(",", "{", "}"),
        "templates" to templates.keys.sorted().map { key ->
            val t = templates.getValue(key)
            obj(
                "key" to q(t.key), "sender" to q(t.sender), "count" to t.count.toString(), "sampleId" to q(t.sampleId),
                "guess" to q(t.guess?.name), "confidence" to "%.4f".format(java.util.Locale.ROOT, t.confidence),
                "provenOut" to t.provenOut.toString(), "provenIn" to t.provenIn.toString(),
                "proven" to TemplateInference.isProven(t).toString(),
            )
        }.let(::arr),
        "accounts" to arr(accounts.map { a ->
            obj(
                "id" to q(a.id), "name" to q(a.name), "bankName" to q(a.bankName), "last4" to q(a.last4),
                "currency" to q(a.currency), "opening" to a.openingBalanceMinor.toString(),
                "openingAt" to a.openingAtMillis.toString(), "senderIds" to arr(a.senderIds.sorted().map(::q)),
                "needsBalance" to a.needsBalance.toString(), "aliases" to arr(a.aliases.sorted().map(::q)),
                "color" to a.color.toString(),
            )
        }),
        "routes" to routes.joinToString(",", "{", "}"),
    )
    File(args[1]).writeText(out + "\n", Charsets.UTF_8)
    println("${messages.size} messages, ${accounts.size} accounts, ${templates.size} kinds -> ${args[1]}")
}
