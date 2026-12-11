// custom.js —— DevBox HomePage 凭证一键复制（DL-007）
// 将卡片描述中的 口令/token/key 值包上可点击复制；点击值 → 复制到剪贴板并闪一下提示。
(function () {
  'use strict';
  var RE = /(口令|token=|key=)\s*([A-Za-z0-9._~=-]{8,})/g;

  function copy(text, el) {
    var done = function () {
      el.style.textDecoration = 'underline';
      el.title = '已复制 ✓';
      setTimeout(function () {
        el.style.textDecoration = '';
        el.title = '点击复制';
      }, 800);
    };
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(done, done);
    } else {
      var ta = document.createElement('textarea');
      ta.value = text;
      document.body.appendChild(ta);
      ta.select();
      try { document.execCommand('copy'); } catch (e) {}
      document.body.removeChild(ta);
      done();
    }
  }

  function enhance(root) {
    var nodes = (root || document).querySelectorAll(
      '.information-widget, .service-card, .service-description, .descriptionwrap, .service_description'
    );
    nodes.forEach(function (node) {
      if (node.dataset.credCopy === '1') return;
      var html = node.innerHTML;
      if (!/(口令|token=|key=)/.test(html)) return;
      // 只包纯文本部分，避免破坏已有 <a>/图标结构：逐文本节点处理
      var walker = document.createTreeWalker(node, NodeFilter.SHOW_TEXT, null);
      var texts = [];
      while (walker.nextNode()) texts.push(walker.currentNode);
      texts.forEach(function (t) {
        if (!/(口令|token=|key=)/.test(t.nodeValue)) return;
        var frag = document.createDocumentFragment();
        var last = 0;
        t.nodeValue.replace(RE, function (m, label, val, idx) {
          frag.appendChild(document.createTextNode(t.nodeValue.slice(last, idx)));
          var span = document.createElement('span');
          span.textContent = val;
          span.className = 'cred-copy';
          span.title = '点击复制';
          span.style.cssText =
            'cursor:pointer;border-bottom:1px dashed currentColor;user-select:all;';
          span.onclick = function (ev) {
            ev.preventDefault();
            ev.stopPropagation();
            copy(val, span);
          };
          frag.appendChild(span);
          last = idx + m.length;
          return m;
        });
        if (last < t.nodeValue.length) {
          frag.appendChild(document.createTextNode(t.nodeValue.slice(last)));
        }
        t.parentNode.replaceChild(frag, t);
      });
      node.dataset.credCopy = '1';
    });
  }

  new MutationObserver(function () { enhance(document); }).observe(document.body, {
    childList: true,
    subtree: true,
  });
  enhance(document);
})();
