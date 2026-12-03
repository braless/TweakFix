# 微信 iOS 表情发送 Hook 思路（实测版）

## 0. 环境

- 设备：越狱 iOS，frida-server 地址 `192.168.0.235:27042`
- Frida 版本：17.23.2
- 本机 Node：
  ```bash
  /Users/oaife/.local/share/rea/node-v24.22.1/bin/node
  ```
- Frida 模块：
  ```
  /Users/oaife/.local/share/rea/node_modules/frida
  ```
- 微信主进程名精确匹配（必须排除通知扩展）：
  ```js
  ps.find(p => /^(微信|WeChat)$/.test(p.name || ''))
  ```

---

## 1. 已实测确认的调用链

### 链路 A：自定义表情包（点表情包图片直接发送）★ 最清晰

```
-[EmoticonBoardView onTapEmoticonWrap:atIndex:maxCountPerLine:fromSection:]
  ↓
-[BaseMsgContentViewController SendEmoticonMesssageToolView:]
  ↓
-[BaseMsgContentLogicController SendEmoticonMessage:]      ★ 核心底层发消息方法
  ↓
-[CMessageWrap setM_uiMessageType:]    （参数 0x2f = 47 = 表情消息类型）
```

### 链路 B：QQ 表情 / emoji（点表情 → 选表情 → 点发送按钮）

```
-[UICollectionView touchesEnded:withEvent:]
  ↓
-[EmoticonBoardCrossCollectionQQEmojiPageCell collectionView:didSelectItemAtIndexPath:]
  ↓
-[EmoticonBoardView onTapQQEmojiWithCode:isRecentUse:atIndex:maxCountPerLine:]   （加入输入框）
  ↓
-[EmoticonBoardView onTapQQEmojiSendButton]     （点发送按钮）
  ↓
-[MMInputToolView onSendButtonClicked]          （走文本发送通道）
```

### 链路 C：快捷表情栏

```
-[MMQuickSendEmoticonView collectionView:didSelectItemAtIndexPath:]
```

---

## 2. 推荐 Hook 点（按用途选）

| 用途 | 推荐方法 | 说明 |
|---|---|---|
| **拦截所有自定义表情包发送** | `-[BaseMsgContentLogicController SendEmoticonMessage:]` | 最底层、唯一入口，参数就是 CMessageWrap，最佳 hook 点 |
| UI 层拦截（可拿到 indexPath/位置信息） | `-[EmoticonBoardView onTapEmoticonWrap:atIndex:maxCountPerLine:fromSection:]` | 上层，能拿到点击位置 |
| 拦截 QQ 表情加入输入框 | `-[EmoticonBoardView onTapQQEmojiWithCode:isRecentUse:atIndex:maxCountPerLine:]` | 第一个参数就是表情 code |
| 拦截 QQ 表情发送按钮 | `-[EmoticonBoardView onTapQQEmojiSendButton]` | UI 入口 |
| QQ 表情真正发送 | `-[MMInputToolView onSendButtonClicked]` | 文本通道，更底层还没完全追完 |

**注意方法名拼写**：`SendEmoticonMesssageToolView:` 里的 `Messsage` 是三个 s，这是微信自己的拼写错误，照抄即可。

---

## 3. Frida 脚本模板（安全版，可直接用）

核心原则：**只 hook 具体方法实现，绝不全局长期 hook objc_msgSend**。

```js
const frida = require('/Users/oaife/.local/share/rea/node_modules/frida');
const DEVICE = '192.168.0.235:27042';

const script = `
function log(s){ send(s); }
// Frida 17: ObjC 全局不可用，用底层 C API
var oc    = new NativeFunction(Module.findGlobalExportByName('objc_getClass'),'pointer',['pointer']);
var cim   = new NativeFunction(Module.findGlobalExportByName('class_getInstanceMethod'),'pointer',['pointer','pointer']);
var mgimp = new NativeFunction(Module.findGlobalExportByName('method_getImplementation'),'pointer',['pointer']);
var srn   = new NativeFunction(Module.findGlobalExportByName('sel_registerName'),'pointer',['pointer']);

function hookM(cls, sel){
  var c = oc(Memory.allocUtf8String(cls));
  if(c.isNull()){ log('NOT FOUND ' + cls); return; }
  var m = cim(c, srn(Memory.allocUtf8String(sel)));
  if(m.isNull()){ log('NO METHOD -[' + cls + ' ' + sel + ']'); return; }
  try {
    Interceptor.attach(mgimp(m), {
      onEnter:function(args){
        log('HIT -[' + cls + ' ' + sel + '] self=' + args[0] + ' arg2=' + args[2]);
      }
    });
    log('[+] hooked -[' + cls + ' ' + sel + ']');
  } catch(e){ log('skip: ' + e.message); }
}

// 核心 hook 点
hookM('BaseMsgContentLogicController', 'SendEmoticonMessage:');
hookM('BaseMsgContentViewController',  'SendEmoticonMesssageToolView:');
hookM('EmoticonBoardView', 'onTapEmoticonWrap:atIndex:maxCountPerLine:fromSection:');
hookM('EmoticonBoardView', 'onTapQQEmojiWithCode:isRecentUse:atIndex:maxCountPerLine:');
hookM('EmoticonBoardView', 'onTapQQEmojiSendButton');
hookM('MMInputToolView',   'onSendButtonClicked');

log('=== READY ===');
`;

(async()=>{
  const mgr = await frida.getDeviceManager();
  const dev = await mgr.addRemoteDevice(DEVICE);
  let t = null;
  // PID 会变，必须每次重新查找主进程
  for(let r=0;r<20&&!t;r++){
    const ps = await dev.enumerateProcesses();
    t = ps.find(p => /^(微信|WeChat)$/.test(p.name || ''));
    if(!t) await new Promise(x=>setTimeout(x,500));
  }
  if(!t){ console.log('no wechat'); process.exit(1); }
  console.log('PID='+t.pid);
  const s = await dev.attach(t.pid);
  const sc = await s.createScript(script);
  sc.message.connect(m=>{
    if(m.type==='send') console.log(m.payload);
    else console.log('[msg] '+JSON.stringify(m));
  });
  await sc.load();
  setInterval(function(){},1000); // 保活，必须有
  await new Promise(()=>{});
})().catch(e=>{ console.error('ERR',e.message); process.exit(1); });
```

运行：
```bash
/Users/oaife/.local/share/rea/node-v24.22.1/bin/node xxx.js
```

---

## 4. Theos Tweak 代码（推荐用于正式 tweak）

```objc
#import <UIKit/UIKit.h>

%hook BaseMsgContentLogicController

// ★ 自定义表情包发送的唯一底层入口
- (void)SendEmoticonMessage:(id)msgWrap {
    NSLog(@"[WeChatHook] SendEmoticonMessage: msgWrap=%@", msgWrap);
    // 在这里做你的逻辑：拦截 / 修改 / 替换表情
    %orig;
}

%end

%hook BaseMsgContentViewController

- (void)SendEmoticonMesssageToolView:(id)toolView {
    NSLog(@"[WeChatHook] SendEmoticonMesssageToolView:");
    %orig;
}

%end

%hook EmoticonBoardView

// 自定义表情包点击（UI 层，能拿到位置）
- (void)onTapEmoticonWrap:(id)wrap
                  atIndex:(unsigned long)index
          maxCountPerLine:(unsigned long)maxCount
               fromSection:(unsigned long)section {
    NSLog(@"[WeChatHook] 表情包 index=%lu section=%lu", index, section);
    %orig;
}

// QQ 表情加入输入框
- (void)onTapQQEmojiWithCode:(id)code
                 isRecentUse:(BOOL)recent
                     atIndex:(unsigned long)index
              maxCountPerLine:(unsigned long)maxCount {
    NSLog(@"[WeChatHook] QQ表情 code=%@ index=%lu", code, index);
    %orig;
}

// QQ 表情发送按钮
- (void)onTapQQEmojiSendButton {
    NSLog(@"[WeChatHook] QQ表情发送按钮");
    %orig;
}

%end
```

注意：微信这些方法是**私有方法**，头文件里没有声明。Theos 里直接写方法签名即可，不需要 import 私有头文件。如果 `%hook` 报方法找不到，用 `%c` + `objc_getClass` + `class_getInstanceMethod` 动态 hook。

---

## 5. 踩坑记录（必看，否则会重复踩）

### 坑 1：全局 hook objc_msgSend 会闪退
- 之前全局长时间 hook `objc_msgSend` + 做 backtrace，残留进程 CPU 占用 185%，导致微信闪退。
- **绝对不要全局长期 hook objc_msgSend**。
- 如果要用，只在目标方法执行的极短窗口内开启，并限制记录上限（如 300 条），做完立即关闭。

### 坑 2：Frida 17 API 变化
- `ObjC` 全局不可用 → 用底层 C API（`objc_getClass` / `class_getInstanceMethod` / `method_getImplementation` / `sel_registerName`）。
- `Memory.readPointer()` / `Memory.readUInt()` 不可用 → 改用 `ptr.add(offset).readPointer()` / `ptr.readUInt()`。
- 不要用 `Module.findExportByName(null, ...)` → 用 `Module.findGlobalExportByName(...)`。

### 坑 3：Node 模板字符串换行
- 在 Node 里写 Frida 脚本（反引号模板字符串）时，Frida JS 内部的字符串换行必须**双转义**：`'\n'` 要写成 `'\\n'`，否则报 `SyntaxError: unexpected end of string`。

### 坑 4：微信 PID 会变
- 微信经常重启，PID 每次都不一样。脚本里必须**每次动态查找主进程**，不能写死 PID。
- 也要排除 `WeChatNotificationServiceExtension`，只匹配 `^(微信|WeChat)$`。

### 坑 5：部分方法无法 hook
- Frida 17 对某些地址会报 `unable to intercept function at 0x...; please file a bug`。
- 解决：`Interceptor.attach` 外面套 `try/catch`，跳过失败的方法继续执行。
- 已知无法 hook 的：`BaseMsgContentLogicController` 的 `AddMsg:MsgWrap:` / `preAddMsg:msgWrap:`，`CMessageWrap` 的 `senderHeadImgUrl` 等。

### 坑 6：脚本保活
- Node 脚本跑完 `await sc.load()` 后如果不保活会直接退出。
- 必须加 `setInterval(function(){}, 1000)` 或 `await new Promise(()=>{})`。

### 坑 7：Stalker 事件解析
- 试过用 Stalker 追 `SendEmoticonMessage:` 内部调用，但 Frida 17 的 `Stalker.parse` 格式有变化，解析结果为空。
- 建议优先用 method hook 而不是 Stalker。

---

## 6. 还没追完的部分（可选后续）

QQ 表情/emoji 走的是文本发送通道：

```
-[EmoticonBoardView onTapQQEmojiSendButton]
  → -[MMInputToolView onSendButtonClicked]
    → ??? （更底层的文本发送方法还没确认）
```

候选方法（从 dump 里看到，还没验证是否在这条链上）：
- `-[MMInputToolView sendMsgWithText:]`
- `-[MMInputToolView sendMessage:]`
- `-[BaseMsgContentViewController AsyncSendMessage:replyingMsg:referPartialInfo:isPasted:]`
- `-[BaseMsgContentViewController sendMsgWithText:]`

如果需要，可以批量 hook 这几个方法 + `onSendButtonClicked` 作为 trigger，发一个 QQ 表情验证。

---

## 7. 文件索引（本次分析产生的脚本）

工作目录 `/Users/oaife/Documents/ChatGPT/Tweak/`：

- `trace_chain_safe.js` — 安全版，抓到自定义表情包链路（19 hook）
- `trace_chain_deep.js` — 深挖版，抓到 `SendEmoticonMessage:`（25 hook）
- `trace_both_safe.js` — 同时抓两条链路（最终确认版）
- `trace_msg_window.js` — 时间窗口版（有风险，不推荐）
- `trace_stalker.js` — Stalker 版（解析失败，不推荐）
- `hook_confirm2.js` — 最初确认表情面板点击方法
- `list_methods.js` / `dump_candidates.js`(/tmp) — 枚举类方法

日志：
- `/private/tmp/wechat_chain_safe.log`
- `/private/tmp/wechat_chain_deep.log`
- `/private/tmp/wechat_both_safe.log`
