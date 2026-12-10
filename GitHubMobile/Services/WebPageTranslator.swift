import Foundation
import NaturalLanguage
import SwiftUI
import Translation
import WebKit

/// 应用内网页（网页端 / 邮箱登录）的「翻译成中文」。
/// 只用手机本地的 Apple Translation 框架；网页正文不会发给任何第三方翻译服务。
@MainActor
final class WebPageTranslator: NSObject, ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var status: String?
    @Published private(set) var working = false
    /// 变化时让 SwiftUI 重新检查 translationTask 的配置。
    @Published private(set) var sessionRevision = 0

    weak var webView: WKWebView?

    private var configBox: Any?
    private var pending: [(id: String, text: String)] = []
    private var cache: [String: String] = [:]
    private var wake: AsyncStream<Void>.Continuation?
    private var generation = 0

    static let downloadHint = "如果系统弹出提示，请允许下载英语和简体中文的翻译语言包。翻译在手机本地完成，网页正文不会发送到第三方翻译网站。"

    var buttonTitle: String { enabled ? "显示原文" : "翻译成中文" }

    // MARK: 按钮

    func toggle() {
        if enabled {
            stop()
        } else {
            start()
        }
    }

    private func start() {
        guard #available(iOS 18.0, *) else {
            status = "本机翻译需要 iOS 18 或更新的系统。这台手机的系统版本较低，暂时不能把网页翻译成中文。"
            return
        }
        enabled = true
        working = true
        status = "正在准备本机翻译。" + Self.downloadHint
        if var existing = configBox as? TranslationSession.Configuration {
            // 上一次会话可能已经结束（例如用户拒绝下载），让 translationTask 重新给一个会话。
            existing.invalidate()
            configBox = existing
        } else {
            configBox = TranslationSession.Configuration(
                source: Locale.Language(identifier: "en"),
                target: Locale.Language(identifier: "zh-Hans")
            )
        }
        sessionRevision += 1
        setPageEnabled(true)
    }

    private func stop() {
        enabled = false
        working = false
        status = nil
        pending.removeAll()
        setPageEnabled(false)
    }

    /// 页面整页加载完成后，如果翻译开着，继续翻译新页面。
    func pageDidFinishLoading() {
        guard enabled else { return }
        setPageEnabled(true)
    }

    private func setPageEnabled(_ on: Bool) {
        guard let webView else { return }
        let flag = on ? "true" : "false"
        webView.evaluateJavaScript("window.__lanTranslate && window.__lanTranslate.setEnabled(\(flag));", completionHandler: nil)
    }

    // MARK: 网页发来的文字

    fileprivate func receive(_ items: [(id: String, text: String)]) {
        guard enabled else { return }
        var ready: [(id: String, text: String)] = []
        for item in items {
            if let cached = cache[item.text] {
                ready.append((item.id, cached))
            } else if Self.looksEnglish(item.text), !pending.contains(where: { $0.id == item.id && $0.text == item.text }) {
                pending.append(item)
            }
        }
        if !ready.isEmpty {
            apply(ready)
        }
        if !pending.isEmpty {
            working = true
            wake?.yield(())
        }
    }

    /// 只把英文交给「英语 → 简体中文」的会话；中文和其他语言跳过。
    static func looksEnglish(_ text: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let language = recognizer.dominantLanguage else { return true }
        if language == .english { return true }
        if language == .simplifiedChinese || language == .traditionalChinese { return false }
        let confidence = recognizer.languageHypotheses(withMaximum: 1)[language] ?? 0
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        // 很短的界面词（如 "Star"、"Code"）语言识别不稳，按英文处理。
        if letters < 16 { return confidence < 0.9 }
        return confidence < 0.6
    }

    private func apply(_ items: [(id: String, text: String)]) {
        guard enabled, let webView, !items.isEmpty else { return }
        let payload: [String: Any] = ["items": items.map { ["id": $0.id, "text": $0.text] }]
        Task { @MainActor in
            _ = try? await webView.callAsyncJavaScript(
                "if (window.__lanTranslate) { window.__lanTranslate.apply(payload); }",
                arguments: ["payload": payload],
                in: nil,
                contentWorld: .page
            )
        }
    }

    // MARK: Apple Translation 会话

    @available(iOS 18.0, *)
    var configuration: TranslationSession.Configuration? {
        configBox as? TranslationSession.Configuration
    }

    @available(iOS 18.0, *)
    func serve(_ session: TranslationSession) async {
        generation += 1
        let mine = generation
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        wake?.finish()
        wake = continuation

        let availability = LanguageAvailability()
        let state = await availability.status(
            from: Locale.Language(identifier: "en"),
            to: Locale.Language(identifier: "zh-Hans")
        )
        if state == .supported, enabled {
            status = "本机还没有下载翻译语言包。" + Self.downloadHint
        }

        do {
            try await session.prepareTranslation()
        } catch {
            if mine == generation { fail(error) }
            return
        }

        if enabled { status = nil }
        if pending.isEmpty { working = false }

        if !pending.isEmpty { continuation.yield(()) }
        for await _ in stream {
            if Task.isCancelled { break }
            await drain(session, generation: mine)
        }
    }

    @available(iOS 18.0, *)
    private func drain(_ session: TranslationSession, generation mine: Int) async {
        while enabled, !pending.isEmpty, mine == generation {
            let batch = pending
            pending.removeAll()
            var order: [String] = []
            var idsByText: [String: [String]] = [:]
            for item in batch {
                if let cached = cache[item.text] {
                    apply([(item.id, cached)])
                    continue
                }
                if idsByText[item.text] == nil { order.append(item.text) }
                idsByText[item.text, default: []].append(item.id)
            }
            guard !order.isEmpty else { continue }
            let requests = order.enumerated().map { index, text in
                TranslationSession.Request(sourceText: text, clientIdentifier: String(index))
            }
            do {
                let responses = try await session.translations(from: requests)
                var results: [(id: String, text: String)] = []
                for response in responses {
                    guard let key = response.clientIdentifier, let index = Int(key), index < order.count else { continue }
                    let source = order[index]
                    let translated = response.targetText
                    guard !translated.isEmpty else { continue }
                    cache[source] = translated
                    for id in idsByText[source] ?? [] {
                        results.append((id, translated))
                    }
                }
                apply(results)
                if enabled, pending.isEmpty { status = nil }
            } catch {
                if mine == generation { fail(error) }
                return
            }
        }
        if pending.isEmpty { working = false }
    }

    private func fail(_ error: Error) {
        working = false
        if error is CancellationError { return }
        enabled = false
        pending.removeAll()
        setPageEnabled(false)
        status = "本机翻译没有完成。" + Self.downloadHint + "可以再点「翻译成中文」重试。"
    }
}

extension WebPageTranslator: WKScriptMessageHandler {
    nonisolated func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "lanTranslate",
              let body = message.body as? [String: Any],
              (body["type"] as? String) == "texts",
              let raw = body["items"] as? [[String: Any]] else { return }
        let items: [(id: String, text: String)] = raw.compactMap { entry in
            guard let id = entry["id"] as? String, let text = entry["text"] as? String else { return nil }
            return (id, text)
        }
        guard !items.isEmpty else { return }
        Task { @MainActor in
            self.receive(items)
        }
    }
}

/// 把 Apple Translation 的会话接到网页翻译器上。iOS 18 起可用；由系统界面提供的会话可以请求下载语言包。
struct LocalTranslationHost: ViewModifier {
    @ObservedObject var translator: WebPageTranslator

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.modifier(LocalTranslationHost18(translator: translator))
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
private struct LocalTranslationHost18: ViewModifier {
    @ObservedObject var translator: WebPageTranslator

    func body(content: Content) -> some View {
        let _ = translator.sessionRevision
        content.translationTask(translator.configuration) { session in
            await translator.serve(session)
        }
    }
}

enum WebPageTranslationScript {
    static let source = #"""
(function () {
  if (window.__lanTranslate) { return; }

  var SKIP_TAGS = {
    SCRIPT: 1, STYLE: 1, NOSCRIPT: 1, TEMPLATE: 1, CODE: 1, PRE: 1, KBD: 1, SAMP: 1,
    TEXTAREA: 1, SVG: 1, MATH: 1, CANVAS: 1, VIDEO: 1, AUDIO: 1, IFRAME: 1, OBJECT: 1, EMBED: 1,
    HEAD: 1, TITLE: 1
  };
  var CODE_SELECTOR = ".blob-code, .blob-code-inner, .highlight, .cm-editor, .cm-content, .react-code-text, .react-code-lines, .react-blob-print-hide, .markdown-alert code";
  var ATTRS = ["placeholder", "aria-label", "title", "alt", "aria-placeholder", "data-confirm"];

  var records = new WeakMap(); // node -> { text: {orig, applied, skip}, attrs: { name: {orig, applied} } }
  var targets = {};            // id -> { node, attr }
  var seq = 1;
  var enabled = false;
  var applying = false;
  var timer = null;
  var observed = [];

  function rec(node) {
    var r = records.get(node);
    if (!r) { r = { text: null, attrs: null }; records.set(node, r); }
    return r;
  }

  function splitWS(value) {
    var m = /^(\s*)([\s\S]*?)(\s*)$/.exec(value || "");
    return { lead: m[1], core: m[2], trail: m[3] };
  }

  function worthTranslating(core) {
    if (!core || core.length > 3000) { return false; }
    var latin = (core.match(/[A-Za-z\u00C0-\u024F]/g) || []).length;
    if (latin === 0) { return false; }
    var cjk = (core.match(/[\u3400-\u9FFF]/g) || []).length;
    if (cjk > 0 && cjk >= latin) { return false; }
    if (/^(https?:\/\/|www\.)\S*$/i.test(core)) { return false; }
    if (/^\S+@\S+\.\S+$/.test(core)) { return false; }
    if (/^[0-9a-f]{7,40}$/i.test(core)) { return false; }
    return true;
  }

  function skippedElement(el) {
    if (!el || el.nodeType !== 1) { return true; }
    if (SKIP_TAGS[el.tagName]) { return true; }
    if (el.isContentEditable) { return true; }
    var t = el.getAttribute && el.getAttribute("translate");
    if (t && t.toLowerCase() === "no") { return true; }
    if (el.classList && el.classList.contains("notranslate")) { return true; }
    try { if (el.closest && el.closest(CODE_SELECTOR)) { return true; } } catch (e) {}
    return false;
  }

  function idFor(node, attr) {
    var r = rec(node);
    if (!attr) {
      if (!r.text) { r.text = { orig: null, applied: null, skip: false, id: null }; }
      if (!r.text.id) { r.text.id = "t" + (seq++); targets[r.text.id] = { node: node, attr: null }; }
      return r.text.id;
    }
    if (!r.attrs) { r.attrs = {}; }
    if (!r.attrs[attr]) { r.attrs[attr] = { orig: null, applied: null, id: null }; }
    if (!r.attrs[attr].id) { r.attrs[attr].id = "a" + (seq++); targets[r.attrs[attr].id] = { node: node, attr: attr }; }
    return r.attrs[attr].id;
  }

  function considerText(node, items) {
    var parent = node.parentElement || (node.parentNode && node.parentNode.host) || null;
    if (parent && skippedElement(parent)) { return; }
    var value = node.nodeValue || "";
    var r = rec(node);
    if (!r.text) { r.text = { orig: null, applied: null, skip: false, id: null }; }
    var st = r.text;
    if (st.skip) { return; }
    if (st.orig === null) {
      st.orig = value;
    } else if (value !== st.orig && value !== st.applied) {
      // 页面自己改了这段文字（例如动态加载的新内容），以新内容为原文。
      st.orig = value;
      st.applied = null;
    }
    if (st.applied !== null && value === st.applied) { return; }
    var core = splitWS(st.orig).core;
    if (!worthTranslating(core)) { return; }
    items.push({ id: idFor(node, null), text: core });
  }

  function considerAttrs(el, items) {
    if (!el.hasAttribute) { return; }
    for (var i = 0; i < ATTRS.length; i++) {
      var name = ATTRS[i];
      if (!el.hasAttribute(name)) { continue; }
      var value = el.getAttribute(name) || "";
      var r = rec(el);
      if (!r.attrs) { r.attrs = {}; }
      if (!r.attrs[name]) { r.attrs[name] = { orig: null, applied: null, id: null }; }
      var st = r.attrs[name];
      if (st.orig === null) {
        st.orig = value;
      } else if (value !== st.orig && value !== st.applied) {
        st.orig = value;
        st.applied = null;
      }
      if (st.applied !== null && value === st.applied) { continue; }
      var core = splitWS(st.orig).core;
      if (!worthTranslating(core)) { continue; }
      items.push({ id: idFor(el, name), text: core });
    }
  }

  function observe(root) {
    if (observed.indexOf(root) >= 0) { return; }
    observed.push(root);
    try {
      observer.observe(root, {
        subtree: true, childList: true, characterData: true, attributes: true,
        attributeFilter: ATTRS
      });
    } catch (e) {}
  }

  function collect(root, items) {
    if (!root) { return; }
    var doc = root.ownerDocument || root;
    observe(root);
    var walker;
    try {
      walker = doc.createTreeWalker(root, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, null);
    } catch (e) { return; }
    var node = root;
    var first = true;
    while (node) {
      if (!first || node.nodeType === 1 || node.nodeType === 3) {
        if (node.nodeType === 1) {
          if (skippedElement(node)) {
            // 跳过整个子树
            var skipRoot = node;
            var next = walker.nextNode();
            while (next && skipRoot.contains(next)) { next = walker.nextNode(); }
            node = next;
            first = false;
            continue;
          }
          considerAttrs(node, items);
          if (node.shadowRoot) { collect(node.shadowRoot, items); }
        } else if (node.nodeType === 3) {
          considerText(node, items);
        }
      }
      first = false;
      node = walker.nextNode();
    }
  }

  function post(items) {
    try {
      window.webkit.messageHandlers.lanTranslate.postMessage({ type: "texts", items: items });
    } catch (e) {}
  }

  function scan() {
    timer = null;
    if (!enabled) { return; }
    var items = [];
    collect(document.documentElement, items);
    var seen = {};
    var unique = [];
    for (var i = 0; i < items.length; i++) {
      if (seen[items[i].id]) { continue; }
      seen[items[i].id] = 1;
      unique.push(items[i]);
    }
    if (unique.length) { post(unique); }
  }

  function scheduleScan(delay) {
    if (!enabled) { return; }
    if (timer) { return; }
    timer = setTimeout(scan, delay || 300);
  }

  var observer = new MutationObserver(function () {
    if (applying || !enabled) { return; }
    scheduleScan(350);
  });

  function alive(node) {
    if (!node) { return false; }
    if (node.isConnected === false) { return false; }
    return true;
  }

  function applyOne(id, translated) {
    var target = targets[id];
    if (!target || typeof translated !== "string" || !translated) { return; }
    var node = target.node;
    if (!alive(node)) { return; }
    var r = rec(node);
    if (target.attr) {
      var st = r.attrs && r.attrs[target.attr];
      if (!st || st.orig === null) { return; }
      var parts = splitWS(st.orig);
      var next = parts.lead + translated + parts.trail;
      if (node.getAttribute(target.attr) !== next) { node.setAttribute(target.attr, next); }
      st.applied = next;
    } else {
      var ts = r.text;
      if (!ts || ts.orig === null) { return; }
      var tp = splitWS(ts.orig);
      var tnext = tp.lead + translated + tp.trail;
      if (node.nodeValue !== tnext) { node.nodeValue = tnext; }
      ts.applied = tnext;
    }
  }

  function restoreNode(node) {
    var r = records.get(node);
    if (!r) { return; }
    if (node.nodeType === 3 && r.text && r.text.orig !== null) {
      if (r.text.applied !== null && node.nodeValue === r.text.applied && node.nodeValue !== r.text.orig) {
        node.nodeValue = r.text.orig;
      }
      r.text.applied = null;
    }
    if (node.nodeType === 1 && r.attrs) {
      for (var name in r.attrs) {
        var st = r.attrs[name];
        if (!st || st.orig === null || st.applied === null) { continue; }
        if (node.getAttribute(name) === st.applied && st.applied !== st.orig) {
          node.setAttribute(name, st.orig);
        }
        st.applied = null;
      }
    }
  }

  function restoreAll() {
    var roots = [document.documentElement].concat(observed);
    var done = [];
    for (var i = 0; i < roots.length; i++) {
      var root = roots[i];
      if (!root || done.indexOf(root) >= 0) { continue; }
      done.push(root);
      var doc = root.ownerDocument || root;
      var walker;
      try { walker = doc.createTreeWalker(root, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, null); } catch (e) { continue; }
      restoreNode(root);
      var node;
      while ((node = walker.nextNode())) {
        restoreNode(node);
        if (node.nodeType === 1 && node.shadowRoot && done.indexOf(node.shadowRoot) < 0) { roots.push(node.shadowRoot); }
      }
    }
  }

  function hookHistory() {
    try {
      var wrap = function (fn) {
        return function () {
          var ret = fn.apply(this, arguments);
          scheduleScan(500);
          return ret;
        };
      };
      history.pushState = wrap(history.pushState);
      history.replaceState = wrap(history.replaceState);
    } catch (e) {}
    window.addEventListener("popstate", function () { scheduleScan(500); });
    window.addEventListener("pageshow", function () { scheduleScan(300); });
  }

  window.__lanTranslate = {
    setEnabled: function (on) {
      on = !!on;
      if (on === enabled) {
        if (on) { scheduleScan(50); }
        return true;
      }
      enabled = on;
      applying = true;
      try {
        if (enabled) {
          if (document.documentElement) { observe(document); }
        } else {
          restoreAll();
        }
      } finally {
        setTimeout(function () { applying = false; }, 0);
      }
      if (enabled) { scheduleScan(30); }
      try {
        window.webkit.messageHandlers.lanTranslate.postMessage({ type: "state", enabled: enabled });
      } catch (e) {}
      return true;
    },
    apply: function (payload) {
      if (!enabled || !payload) { return 0; }
      var list = payload.items || [];
      applying = true;
      var n = 0;
      try {
        for (var i = 0; i < list.length; i++) {
          if (list[i]) { applyOne(list[i].id, list[i].text); n++; }
        }
      } finally {
        setTimeout(function () { applying = false; }, 0);
      }
      return n;
    },
    isEnabled: function () { return enabled; }
  };

  hookHistory();
})();

"""#
}
