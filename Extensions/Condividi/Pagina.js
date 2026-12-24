// Legge la pagina web aperta in Safari: titolo, descrizione e testo dell'articolo, senza menu e pubblicità.
var ArqPad = function () {};
ArqPad.prototype = {
    run: function (args) {
        var kinds = { H1: "heading1", H2: "heading2", H3: "heading3", H4: "heading3", P: "text", LI: "bullet", BLOCKQUOTE: "quote", PRE: "code" };
        var skip = "nav,header,footer,aside,form,button,script,style,noscript,[role=navigation],[aria-hidden=true],[hidden]";
        var root = document.querySelector("article") || document.querySelector("main") || document.querySelector("[role=main]") || document.body;
        var lines = [], size = 0;
        var selected = String(window.getSelection ? window.getSelection() : "").trim();
        if (selected) {
            selected.split(/\n+/).forEach(function (t) { if (t.trim()) { lines.push({ kind: "text", text: t.trim() }); } });
        } else if (root) {
            var nodes = root.querySelectorAll(Object.keys(kinds).join(","));
            for (var i = 0; i < nodes.length && size < 200000 && lines.length < 1500; i++) {
                var n = nodes[i];
                if (n.closest(skip) || (n.parentElement && n.parentElement.closest("li,blockquote,pre"))) { continue; }
                var text = (n.tagName === "PRE" ? n.innerText : n.innerText.replace(/\s+/g, " ")).trim();
                if (!text) { continue; }
                size += text.length;
                lines.push({ kind: kinds[n.tagName], text: text });
            }
        }
        var about = document.querySelector("meta[name=description],meta[property='og:description']");
        args.completionFunction({ title: document.title, url: document.URL, summary: about ? about.content : "", lines: JSON.stringify(lines) });
    },
    finalize: function () {}
};
var ExtensionPreprocessingJS = new ArqPad();
