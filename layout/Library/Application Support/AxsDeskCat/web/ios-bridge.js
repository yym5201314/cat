/* iOS 宿主（SpringBoard 内的 AxsDeskCatController）注入的调用，包装成和 Windows / macOS 版
   完全一样的 window.petAPI，所以 glue.js / cat.js 一行都不用改。

   和 mac 版唯一的差别只有前缀：宿主调用的是 window.__ios.*，不是 window.__mac.*。 */
(() => {
  const h = { pointer: null, keys: null, cmd: null };

  window.petAPI = {
    onPointer: (cb) => { h.pointer = cb; },
    onKeys: (cb) => { h.keys = cb; },
    onCmd: (cb) => { h.cmd = cb; },
    // iOS 版里拖动窗口、弹菜单、转圈都由宿主直接接管，页面这边留空，
    // 和 mac-bridge.js 保持一致：双击判定仍然交给 glue.js，宿主收到 pointerdown
    // 自己也会判一次，但只由宿主发 spin 指令，避免转两圈。
    dragStart: () => {},
    dragEnd: () => {},
    menu: () => {},
    spin: () => {},
  };

  window.__ios = {
    pointer: (x, y) => { if (h.pointer) h.pointer({ x: x, y: y }); },
    keys: (arr) => { if (h.keys) h.keys(arr); },
    cmd: (o) => { if (h.cmd) h.cmd(o); },
    // 宿主用它确认前端已经准备好了
    ping: () => 'pong',
  };
})();
