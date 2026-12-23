#!/usr/bin/env python3
"""Generate small, self-contained fixture books for tests and UI verification."""
from __future__ import annotations

import binascii
import datetime
import os
import struct
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Tests" / "Fixtures"
SAMPLES = ROOT / "samples"
OUT.mkdir(parents=True, exist_ok=True)
SAMPLES.mkdir(parents=True, exist_ok=True)

CHAPTERS = [
    (
        "第一章 旧书店",
        [
            "临江的雨下了整整七天。青石巷尽头那家“留白旧书店”还亮着一盏黄灯，门楣上的木牌被潮气泡得发深，像一块吸饱了墨的旧宣纸。",
            "许晚推门进去的时候，铜铃只响了半声，便被满屋子的纸味和灰尘轻轻按住了。店里没有别的客人，柜台后面坐着一位头发花白的老先生，正低头修补一本脱了线的线装书。",
            "“躲雨？”老先生没有抬头，手里的针却停了停，“还是找书？”",
            "许晚把滴水的伞靠在门边的陶罐旁，说：“都算。要是雨一直不停，我想找一本能读到天晴的书。”",
            "老先生笑了一下，从柜台底下抽出一本蓝布封皮的册子。封面没有书名，只在右下角用细笔写着两个字：渡口。纸页很脆，翻动时发出像雨落在瓦檐上的细响。",
        ],
    ),
    (
        "第二章 借来的伞",
        [
            "许晚在靠窗的藤椅上读了一整个下午。窗玻璃外的雨幕把对岸的灯揉成一团团模糊的橘黄，书里的字却越读越清楚：那是一个关于摆渡人的故事，船每次靠岸，都会有人带走一盏灯。",
            "读到第三十页，她发现页边有一行铅笔小字，笔迹清瘦：“雨声大的时候，书要翻得慢一点。”她抬头看柜台，老先生已经不见了，只剩一盏灯、一本摊开的账册，还有一把挂在门后的竹骨伞。",
            "门外传来渡轮的汽笛。许晚合上书，忽然明白老先生为什么不肯收她的钱。他要她借走的，似乎不是这本书。",
            "她取下竹骨伞，伞柄上缠着一小卷白棉纸，上面写着：沿着河堤一直走，别在路灯下回头。",
        ],
    ),
    (
        "第三章 河堤上的灯",
        [
            "河堤上的风比巷子里大。雨丝斜着落在伞面上，沙沙地响，像有谁在很远的地方翻书。许晚把蓝布册子抱在怀里，沿着湿漉漉的石阶往东走。",
            "每隔十步有一盏旧式路灯。灯光落在积水里，被雨点敲成一圈又一圈的金色年轮。走到第七盏灯下时，她听见身后有脚步声，不紧不慢，和她的步子隔着半个呼吸。",
            "“别回头。”她对自己说。可那脚步声忽然停了，一个年轻人的声音从伞外传来：“你拿的是我爷爷的伞。”",
            "许晚侧过脸。一个穿灰色外套的年轻人站在雨里，手里拎着两只还冒着热气的纸杯。他指了指她怀里的书：“还有那本《渡口》。我找了它很久。”",
            "他叫程砚，是旧书店老先生的孙子。他说，这家书店以前开在渡口边上，后来河道改了，巷子填了，书还在，等的人却不常来了。",
        ],
    ),
    (
        "第四章 迟到的信",
        [
            "两个人躲进河堤尽头的候船亭。程砚把一杯热茶递给许晚，自己捧着另一杯，慢慢说起那本《渡口》的来历。",
            "“我奶奶年轻时在渡口等一个人。等了三个月，船没来，信也没来。后来她开了那家书店，把所有没寄到的信托在书页里。谁读到，就算谁替她收到了。”",
            "许晚低头翻到最后一页。那里夹着一只泛黄的信封，封口没有粘合，上面写着：给愿意慢慢翻书的人。",
            "信很短，只有几行字：“雨会停，船会晚。你不必赶路。留一盏灯，给自己，也给下一个躲雨的人。”",
            "亭外的雨声忽然小了下去。程砚望着河面说：“爷爷并不是要你送书。他只是觉得，这本册子该换一个主人了。”",
        ],
    ),
    (
        "第五章 雨停之前",
        [
            "雨停之前，天边先露出一条很窄的青色。许晚把信重新夹好，合上蓝布册子，问程砚：“那家书店还缺人吗？”",
            "程砚愣了一下，随即笑起来：“缺一个愿意在下雨天慢慢读书的人。”",
            "他们沿着河堤往回走。路灯一盏接一盏地灭了，积水里的天空却亮起来。许晚把竹骨伞收好，还给程砚。走到旧书店门口时，铜铃终于清脆地响了一整声。",
            "老先生站在柜台后面，像从来没有离开过。他看了看许晚，又看了看自己的孙子，什么都没问，只把账册翻到新的一页，推过来一支笔。",
            "许晚在账册上写下日期，又在旁边添了一行小字：今日借出《渡口》一册，借期不限。归还的时候，带一盏灯来。",
            "窗外，最后几滴雨落在青石板上。天晴了。而她知道，有些书读完了，故事才刚开始。",
        ],
    ),
]


def story_text() -> str:
    parts = ["《雨停之前》", "作者：林见鹿", ""]
    for title, ps in CHAPTERS:
        parts.append(title)
        parts.append("")
        for p in ps:
            parts.append("　　" + p)
            parts.append("")
    return "\n".join(parts).rstrip() + "\n"


def write_text_fixtures() -> None:
    text = story_text()
    for target in (OUT / "sample_zh.txt", SAMPLES / "雨停之前_示例.txt"):
        target.write_bytes(text.encode("utf-8"))
    (OUT / "sample_gb18030.txt").write_bytes(text.encode("gb18030"))
    (OUT / "sample_utf16.txt").write_bytes(b"\xff\xfe" + text.encode("utf-16-le"))


def zip_bytes(entries: list[tuple[str, bytes | str, int]]) -> bytes:
    import io

    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as zf:
        for name, content, method in entries:
            if isinstance(content, str):
                content = content.encode("utf-8")
            zi = zipfile.ZipInfo(name, date_time=(2026, 12, 23, 10, 0, 0))
            zi.compress_type = method
            zi.external_attr = 0o644 << 16
            zf.writestr(zi, content)
    return buf.getvalue()


def make_epub() -> bytes:
    container = """<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>"""

    chapters = [
        (
            "第一章 山脚",
            "山谷里的灯",
            [
                "入秋以后，溪水瘦了一圈，露出河床里那些被冲了许多年的白石头。阿禾每天清晨都要从石头上跳过去，到山脚的小学去开门。",
                "学校里只有十二个学生。教室的黑板裂了一道缝，粉笔灰落进去，像细小的雪。她总说：“等山谷里的灯多了，这条路就会亮起来。”",
                "孩子们问她，灯从哪里来。她指了指山顶：“先从最远的那一盏开始。”",
            ],
        ),
        (
            "第二章 第一盏灯",
            "山谷里的灯",
            [
                "第一盏灯是修钟表的周伯装上的。他把铺子门口用了二十年的灯罩擦得透亮，又接了一段新电线。",
                "灯亮的那一晚，半个山谷的人都来了。有人端着饭碗，有人抱着孩子，大家站在石桥上往上看，谁也没有说话。",
                "阿禾在人群后面悄悄数了数：算上月亮，今晚有两盏灯。",
            ],
        ),
        (
            "第三章 灯与归人",
            "山谷里的灯",
            [
                "后来，卖豆腐的、开邮车的、从城里回来过年的年轻人，都陆续在自家门口装上了灯。",
                "灯光并不都是亮的。有的发黄，有的发白，有一盏还总是闪。可到了夜里，从山腰往下望，整条溪流像被人用温柔的笔画了一遍。",
                "多年以后，阿禾带着学生站在山顶。她问：“现在有多少盏灯？”孩子们争着数，却怎么也数不清。",
                "风从谷底吹上来。阿禾笑了。她知道，最远的那一盏，已经在每个人心里亮了。",
            ],
        ),
    ]

    opf = """<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="bookid" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="bookid">urn:uuid:zhizhi-sample-epub</dc:identifier>
    <dc:title>山谷里的灯</dc:title>
    <dc:creator id="creator">沈青禾</dc:creator>
    <dc:language>zh-CN</dc:language>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="c1" href="Text/Chapter%201.xhtml" media-type="application/xhtml+xml"/>
    <item id="c2" href="Text/chapter2.xhtml" media-type="application/xhtml+xml"/>
    <item id="c3" href="Text/chapter3.xhtml" media-type="application/xhtml+xml"/>
    <item id="css" href="style.css" media-type="text/css"/>
  </manifest>
  <spine>
    <itemref idref="c1"/>
    <itemref idref="c2"/>
    <itemref idref="c3"/>
  </spine>
</package>"""

    nav_items = "".join(
        f'<li><a href="Text/{"Chapter%201.xhtml" if i == 1 else f"chapter{i}.xhtml"}">{t}</a></li>'
        for i, (t, _, _) in enumerate(chapters, 1)
    )
    nav = f"""<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>目录</title></head><body>
<nav epub:type="toc"><h1>目录</h1><ol>{nav_items}</ol></nav>
</body></html>"""

    entries: list[tuple[str, bytes | str, int]] = [
        ("mimetype", "application/epub+zip", zipfile.ZIP_STORED),
        ("META-INF/container.xml", container, zipfile.ZIP_DEFLATED),
        ("OEBPS/content.opf", opf, zipfile.ZIP_DEFLATED),
        ("OEBPS/nav.xhtml", nav, zipfile.ZIP_DEFLATED),
        ("OEBPS/style.css", "body { font-family: serif; line-height: 1.8; }", zipfile.ZIP_DEFLATED),
    ]
    for i, (title, heading, ps) in enumerate(chapters, 1):
        fname = "Chapter 1.xhtml" if i == 1 else f"chapter{i}.xhtml"
        paragraphs = "\n".join(f"<p>{p}</p>" for p in ps)
        xhtml = f"""<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml"><head><title>{title}</title><link rel="stylesheet" href="../style.css"/></head>
<body><section><h2>{heading if False else title}</h2>
{paragraphs}
</section></body></html>"""
        entries.append((f"OEBPS/Text/{fname}", xhtml, zipfile.ZIP_DEFLATED))
    return zip_bytes(entries)


def make_docx() -> bytes:
    content_types = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
 <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
 <Default Extension="xml" ContentType="application/xml"/>
 <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
 <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>
</Types>"""
    rels = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
 <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
 <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>
</Relationships>"""
    core = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/">
<dc:title>纸上的河</dc:title><dc:creator>程野</dc:creator>
</cp:coreProperties>"""

    paragraphs = [
        ("Title", "纸上的河"),
        ("Body", "祖父留下的书桌有三只抽屉。最上面一只放着旧地图，最下面一只放着没写完的信，中间那一只，总是锁着。"),
        ("Heading1", "一、地图上的水声"),
        ("Body", "我小时候以为，地图上那些弯弯曲曲的蓝线只是画出来的。直到有一年夏天，我在抽屉里找到一张泛黄的河道图，手指按上去，竟听见很远的水声。"),
        ("Quote", "“河会改道，写字的人也会老。可你把它画下来，它就永远流在那里。”"),
        ("Body", "祖父在页边写下这句话，墨迹已经淡成了茶色。"),
        ("Heading1", "二、钥匙"),
        ("Body", "中间那只抽屉的钥匙藏在书脊里。那是一本没有书名的旧书，翻开封面，挖空的内页正好放下一枚铜钥匙。"),
        ("Body", "那天夜里，我打开了抽屉。里面没有金银，只有一叠稿纸。第一页上写着：给愿意把故事读完的人。"),
        ("Heading1", "三、下游"),
        ("Body", "如今我也开始写故事。写得很慢，像一条不着急的河。每当写到深夜，我总会想起祖父的那张书桌：三只抽屉，一只装着来处，一只装着去处，还有一只，装着尚未说出口的话。"),
    ]
    body_xml = []
    for style, text in paragraphs:
        escaped = text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
        body_xml.append(
            f'<w:p><w:pPr><w:pStyle w:val="{style}"/></w:pPr>'
            f'<w:r><w:t xml:space="preserve">{escaped}</w:t></w:r></w:p>'
        )
    document = f"""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:body>{"".join(body_xml)}<w:sectPr/></w:body></w:document>"""

    return zip_bytes([
        ("[Content_Types].xml", content_types, zipfile.ZIP_DEFLATED),
        ("_rels/.rels", rels, zipfile.ZIP_DEFLATED),
        ("docProps/core.xml", core, zipfile.ZIP_DEFLATED),
        ("word/document.xml", document, zipfile.ZIP_DEFLATED),
    ])


def make_fb2() -> bytes:
    return """<?xml version="1.0" encoding="UTF-8"?>
<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" xmlns:l="http://www.w3.org/1999/xlink">
<description><title-info>
  <genre>prose</genre>
  <author><first-name>清和</first-name><last-name>顾</last-name></author>
  <book-title>白塔上的钟</book-title>
  <lang>zh</lang>
</title-info></description>
<body>
  <title><p>白塔上的钟</p></title>
  <epigraph><p>钟声并不催促谁，它只是提醒人抬头。</p></epigraph>
  <section>
    <title><p>第一章 钟楼</p></title>
    <p>白塔立在城西的高地上，塔顶的钟已有许多年没有响过。守钟人每天仍会上去，用一块旧绒布把铜钟擦得发亮。</p>
    <p>有人问他：“既然不响了，擦它做什么？”守钟人望着远处的屋顶，说：“等它想响的时候，总得是干净的。”</p>
  </section>
  <section>
    <title><p>第二章 远行的人</p></title>
    <p>那年初冬，一个背着行囊的年轻人来到塔下。他说自己走了很远的路，只为听一听这里的钟声。</p>
    <subtitle>关于等待</subtitle>
    <p>守钟人请他喝了一碗热汤。<emphasis>等待不是站在原地不动</emphasis>，而是把该擦的铜擦亮，把该扫的台阶扫净。</p>
    <cite><p>“等风来的时候，钟会自己开口。”</p></cite>
    <p>年轻人留在塔里住了七天。第八天清晨，第一缕阳光越过山脊，铜钟在风里轻轻晃了一下。</p>
    <p>一声悠长的钟响，穿过薄雾，落进整座城的屋顶和梦里。</p>
  </section>
</body>
<body name="notes"><title><p>注释</p></title><section><p>这里是不应进入正文的注释。</p></section></body>
</FictionBook>""".encode("utf-8")


def make_html() -> bytes:
    return """<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8"><title>风从海上来</title>
<style>body{font-family:serif;} .hidden{display:none}</style>
<script>document.write("不应出现在正文里的脚本");</script></head>
<body>
<article>
<h1>风从海上来</h1>
<p>海岛的清晨总是从雾开始的。雾从礁石之间升起，把码头、桅杆和远处的灯塔都收进一块巨大的白布。&ldquo;船今天会来吗？&rdquo;阿澄问。外婆把晒好的鱼干翻了个面，说：&ldquo;风从海上来的时候，船就快到了。&rdquo;</p>
<h2>一、潮水留下的东西</h2>
<p>退潮以后，沙滩上会留下许多小东西：釉色发青的贝壳、被浪磨圆的玻璃、还有看不出年纪的浮木。阿澄喜欢把它们排成一行，好像这样就能读懂海写下的句子。<br/>有时是一枚生了锈的钥匙，有时是一截蓝白相间的绳子。</p>
<blockquote><p>海从不解释它带来了什么，它只负责把东西送到岸边。</p></blockquote>
<h2>二、灯塔下的名字</h2>
<p>灯塔的墙根刻着许多名字。有些很深，有些被咸风磨得只剩几笔。阿澄在最下面找到一行小字，和母亲的名字一模一样。她伸手摸了摸，石头是凉的，指尖却像触到了一点很久以前的温度。</p>
<hr/>
<h3>傍晚的船</h3>
<p>傍晚时分，海平线上终于出现了一个黑点。它慢慢变大，变成船，变成一声熟悉的汽笛。&nbsp;阿澄沿着防波堤跑起来，风把她的衣角吹得鼓鼓的，像一只刚刚学会飞的鸟。</p>
<p>那天晚上，岛上的人都说，灯塔的光比往常更亮了一些。</p>
</article>
<!-- 这是注释 -->
</body></html>""".encode("utf-8")


def make_markdown() -> bytes:
    return """---
title: 一盏慢灯
author: 周行
---

# 一盏慢灯

> 灯不必很亮，够看清脚下的一页书就好。

## 一、夜行

小镇的车站只有一盏灯。每天最后一班车开走以后，灯光就落在空荡荡的站台上，像一本摊开却没有人读的书。

守灯的人姓陈，大家都叫他**陈叔**。他总说：“慢一点没关系，只要方向是对的。” 这句话后来被很多人写进了[笔记本](https://example.com/notebook)里。

## 二、三个旅人

那天晚上，来了三个赶路的人：

- 一个背着旧提琴的音乐家，他说自己要去看海；
- 一个抱着地图的学生，她想找到地图上没有画出的那条路；
- 还有一位老人，只提着一只很小的箱子。

陈叔给他们每人倒了一杯热茶。

## 三、灯下

> “你们要去的地方，其实都在自己身上。”
>
> 老人说完，把箱子打开。里面没有别的，只有一盏折叠的小灯。

---

后来，车站的灯依然每晚亮着。只是站台上多了一盏、又一盏小灯，都是曾经路过的人寄回来的。

`灯还亮着。`

### 写在最后

如果你也在夜里赶路，不妨慢一点。看一看身边的灯，也替下一个人留一盏。
""".encode("utf-8")


def rtf_escape(text: str) -> str:
    out = []
    for ch in text:
        if ch in "\\{}":
            out.append("\\" + ch)
        elif ord(ch) < 128:
            out.append(ch)
        else:
            data = ch.encode("utf-16-be")
            for i in range(0, len(data), 2):
                unit = int.from_bytes(data[i:i + 2], "big")
                signed = unit if unit < 32768 else unit - 65536
                out.append(f"\\u{signed}?")
    return "".join(out)


def make_rtf() -> bytes:
    paras = [
        ("h1", "山茶花开的时候"),
        ("body", "南方的冬天来得晚。到了腊月，院子里的山茶才慢吞吞地结出花苞，像谁把一小团火藏进了深绿色的叶子里。"),
        ("h2", "一、清晨"),
        ("body", "祖母每天起得很早。她先烧一壶水，再把竹椅搬到廊下，坐在那里看天一点点亮起来。"),
        ("body", "“花有花的时辰，人有人的时辰。”她常说，“急不得。”"),
        ("h2", "二、花开"),
        ("body", "第一朵山茶开在立春前一天。花瓣一层叠着一层，红得并不张扬，倒像旧棉袄里露出的一角绸缎。"),
        ("body", "我伸手想摘，祖母轻轻按住我的手腕：“让它多开几天吧。看花的人，比花更舍不得。”"),
        ("h2", "三、后来"),
        ("body", "很多年过去了。老屋拆了，竹椅也不知去了哪里，可每到冬末，我总会在街角忽然停下脚步。"),
        ("body", "那里有一株山茶，正安静地开着。风一吹，我就又听见祖母慢慢地说：急不得。"),
    ]
    parts = [
        r"{\rtf1\ansi\ansicpg1252\deff0\uc1",
        r"{\fonttbl{\f0\fnil\fcharset0 Songti SC;}}",
        r"{\info{\title " + rtf_escape("山茶花开的时候") + r"}{\author " + rtf_escape("苏禾") + r"}}",
    ]
    for kind, text in paras:
        e = rtf_escape(text)
        if kind == "h1":
            parts.append(r"\pard\fi0\sb120\sa180\qc\fs44\b " + e + r"\par")
        elif kind == "h2":
            parts.append(r"\pard\fi0\sb200\sa100\ql\fs30\b " + e + r"\par")
        else:
            parts.append(r"\pard\fi480\li0\ri0\qj\fs24\b0 " + e + r"\par")
    parts.append("}")
    return "\n".join(parts).encode("ascii")


# ---- MOBI / AZW3 writer ----

def palmdoc_encode(data: bytes) -> bytes:
    """A valid PalmDOC byte stream. Escapes bytes outside literals."""
    out = bytearray()
    for b in data:
        if 0x09 <= b <= 0x7F:
            out.append(b)
        else:
            out.append(0x01)
            out.append(b)
    return bytes(out)


def make_mobi(
    title: str,
    author: str,
    html: str,
    *,
    encoding: int = 65001,
    compression: int = 2,
    extra_flags: int = 1,
    mobi_type: int = 2,
    file_version: int = 6,
    encrypted: bool = False,
    codec: str = "utf-8",
    record_size: int = 4096,
) -> bytes:
    text_bytes = html.encode(codec)
    text_len = len(text_bytes)
    raw_chunks = [text_bytes[i:i + record_size] for i in range(0, len(text_bytes), record_size)]
    records: list[bytes] = []
    for chunk in raw_chunks:
        body = palmdoc_encode(chunk) if compression == 2 else chunk
        # Valid MOBI trailing entries. Calibre-compatible removal works from
        # the end: TBS/index entries first (backward varint size prefixes),
        # then the multibyte overlap entry selected by bit 0.
        flag_bits = extra_flags & 0x7
        trailing = b""
        if flag_bits & 0x4:
            trailing += b"\x81"
        if flag_bits & 0x2:
            trailing += b"\x81"
        if flag_bits & 0x1:
            trailing += b"\x80"
        records.append(body + trailing)

    def exth_record(kind: int, payload: bytes) -> bytes:
        return struct.pack(">II", kind, 8 + len(payload)) + payload

    exth_records = [
        exth_record(100, author.encode(codec)),
        exth_record(503, title.encode(codec)),
        exth_record(204, struct.pack(">I", 201)),
        exth_record(205, struct.pack(">I", 2)),
        exth_record(201, struct.pack(">I", 0xFFFFFFFF)),
    ]
    exth_len = 12 + sum(len(r) for r in exth_records)
    exth = b"EXTH" + struct.pack(">II", exth_len, len(exth_records)) + b"".join(exth_records)
    exth_padding = b"\x00" * ((4 - len(exth) % 4) % 4)
    header_len = 0xE8
    full_name = title.encode(codec)
    full_name_offset = 16 + header_len + len(exth) + len(exth_padding)

    mobi = bytearray(header_len)
    mobi[0:4] = b"MOBI"
    struct.pack_into(">I", mobi, 4, header_len)
    struct.pack_into(">I", mobi, 8, mobi_type)
    struct.pack_into(">I", mobi, 12, encoding)
    struct.pack_into(">I", mobi, 16, 20261223)
    struct.pack_into(">I", mobi, 20, file_version)
    for off in range(0x28, 0x44, 4):
        struct.pack_into(">I", mobi, off, 0xFFFFFFFF)
    struct.pack_into(">I", mobi, 0x44, full_name_offset)
    struct.pack_into(">I", mobi, 0x48, len(full_name))
    struct.pack_into(">I", mobi, 0x4C, 0)
    struct.pack_into(">I", mobi, 0x70, 0x40)
    struct.pack_into(">I", mobi, 0x98, 0xFFFFFFFF)
    struct.pack_into(">I", mobi, 0x9C, 0xFFFFFFFF)
    struct.pack_into(">I", mobi, 0xA0, 0)
    struct.pack_into(">I", mobi, 0xA4, 0)
    struct.pack_into(">H", mobi, 0xB0, 1)
    struct.pack_into(">H", mobi, 0xB2, len(records))
    struct.pack_into(">I", mobi, 0xB4, 1)
    for off in (0xB8, 0xBC, 0xC0, 0xC4, 0xD0, 0xD4, 0xD8, 0xDC):
        struct.pack_into(">I", mobi, off, 0xFFFFFFFF)
    struct.pack_into(">I", mobi, 0xE0, extra_flags)
    struct.pack_into(">I", mobi, 0xE4, 0xFFFFFFFF)

    palm = struct.pack(
        ">HHIHHHH",
        compression,
        0,
        text_len,
        len(records),
        record_size,
        2 if encrypted else 0,
        0,
    )
    rec0 = palm + bytes(mobi) + exth + exth_padding + full_name
    if len(rec0) % 2:
        # not necessary, but mimics typical Palm database alignment
        pass

    all_records = [rec0] + records
    num_records = len(all_records)
    pdb = bytearray(78)
    pdb_name = title.encode("ascii", "ignore")[:31]
    pdb[0:len(pdb_name)] = pdb_name
    pdb[60:64] = b"BOOK"
    pdb[64:68] = b"MOBI"
    struct.pack_into(">H", pdb, 76, num_records)
    offset = 78 + 8 * num_records + 2
    offsets = []
    rec_infos = bytearray()
    for i, rec in enumerate(all_records):
        offsets.append(offset)
        rec_infos += struct.pack(">IB3s", offset, 0, bytes([0, 0, i & 0xFF]))
        offset += len(rec)
    pdb += rec_infos + b"\x00\x00"
    result = bytes(pdb) + b"".join(all_records)
    # Verify our own record offsets are consistent.
    assert len(pdb) == offsets[0]
    return result


def mobi_html(chapters: list[tuple[str, list[str]]], title: str) -> str:
    body = []
    for heading, ps in chapters:
        body.append(f"<h1>{heading}</h1>")
        for p in ps:
            body.append(f"<p>{p}</p>")
    return (
        '<?xml version="1.0" encoding="utf-8"?>'
        '<html><head><guide><reference type="toc" title="目录" filepos="0"/></guide></head><body>'
        + "\n".join(body)
        + "</body></html>"
    )


def write_mobi_fixtures() -> None:
    chapters = [
        ("第一章 灯塔", [
            "海边的雾总在清晨漫上来。守塔人把灯芯剪短了一截，罩上擦得透亮的玻璃。",
            "“今天会有船回来。”他说。风从窗缝里钻进来，把桌角那张旧海图吹得轻轻翻起。",
        ]),
        ("第二章 潮汐", [
            "潮水退下去以后，礁石之间露出一条窄路。少年提着灯，沿着那条路走到滩涂中央，把一只漂流瓶拾了起来。",
            "瓶子里没有信，只有一枚磨得很圆的蓝色玻璃。对着太阳看时，里面像藏着一小片海。",
        ]),
        ("第三章 归港", [
            "傍晚的汽笛声穿过大雾。灯塔的光一圈一圈转过去，像有人在黑板上慢慢画着圆。",
            "船靠岸了。少年把蓝色玻璃放在灯塔的窗台上，跟着提灯的人回家。身后的雾，不知什么时候散开了。",
        ]),
    ]
    html = mobi_html(chapters, "灯塔与潮汐")
    mobi = make_mobi("灯塔与潮汐", "陆遥", html, compression=2, extra_flags=1, format_hint="MOBI") if False else make_mobi(
        "灯塔与潮汐", "陆遥", html, compression=2, extra_flags=1
    )
    (OUT / "sample.mobi").write_bytes(mobi)

    azw3_html = (
        '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>苔痕</title></head><body>'
        "<div><h2>第一章 石阶</h2><p>石阶两旁生着薄薄的青苔，雨后颜色格外好看。她每走一级，都要停下来看一看。</p>"
        "<p>山顶的亭子已经旧了，柱子上的字却还认得出来。风穿过檐角，像翻动一本很旧的册子。</p></div>"
        "<div><h2>第二章 木窗</h2><p>下山时，她在半山腰看见一扇木窗。窗台上摆着两只粗陶碗，碗里盛着刚接的雨水。</p>"
        "<p>“进来坐坐吧。”屋里的人说，“雨停了再走也不迟。”</p></div>"
        "<div><h2>第三章 灯亮</h2><p>她后来常常想起那扇木窗。想起雨水在陶碗里晃动，想起屋里那盏并不明亮的灯。</p>"
        "<p>有些路走一次就记住了。有些人只见一面，便像认识了很久。</p></div>"
        "</body></html>"
    )
    azw3 = make_mobi("苔痕", "顾南枝", azw3_html, compression=2, extra_flags=3, mobi_type=248, file_version=8)
    (OUT / "sample.azw3").write_bytes(azw3)

    cp1252_html = (
        "<html><body><h1>The Lantern Keeper</h1>"
        "<p>Every evening the old keeper climbed the stone stairs and lit the lamp above the bay.</p>"
        "<p>“A small light is enough,” he said, “if it is steady.”</p>"
        "<h1>The Quiet Harbour</h1>"
        "<p>When the boats came home, their sails caught the last gold of the day.</p></body></html>"
    )
    (OUT / "sample_cp1252.mobi").write_bytes(
        make_mobi("The Lantern Keeper", "M. A. Reed", cp1252_html, encoding=1252, codec="cp1252")
    )
    (OUT / "sample_encrypted.azw").write_bytes(
        make_mobi(
            "Encrypted Book", "Someone", "<html><body><p>You should not see this text.</p></body></html>",
            encrypted=True,
        )
    )


def main() -> None:
    write_text_fixtures()
    epub = make_epub()
    (OUT / "sample.epub").write_bytes(epub)
    (SAMPLES / "山谷里的灯_示例.epub").write_bytes(epub)
    (OUT / "sample.docx").write_bytes(make_docx())
    (OUT / "sample.fb2").write_bytes(make_fb2())
    (OUT / "sample.html").write_bytes(make_html())
    (OUT / "sample.md").write_bytes(make_markdown())
    (OUT / "sample.rtf").write_bytes(make_rtf())
    write_mobi_fixtures()
    (OUT / "unsupported.kfx").write_bytes(b"not a real kfx file")
    print("Fixtures written to", OUT)
    for p in sorted(OUT.iterdir()):
        print(f"  {p.name:28} {p.stat().st_size:>8} bytes")
    write_samples()


def write_samples() -> None:
    """Human-friendly copies of the self-written sample books in samples/."""
    import shutil

    mapping = {
        "sample_zh.txt": "雨停之前_示例.txt",
        "sample_gb18030.txt": "雨停之前_GB18030示例.txt",
        "sample.epub": "山谷里的灯_示例.epub",
        "sample.mobi": "灯塔与潮汐_示例.mobi",
        "sample.azw3": "苔痕_示例.azw3",
        "sample.fb2": "白塔上的钟_示例.fb2",
        "sample.html": "风从海上来_示例.html",
        "sample.md": "一盏慢灯_示例.md",
        "sample.docx": "纸上的河_示例.docx",
        "sample.rtf": "山茶花开的时候_示例.rtf",
        "sample.pdf": "雨夜来客_示例.pdf",
    }
    for source, target in mapping.items():
        src = OUT / source
        if src.exists():
            shutil.copyfile(src, SAMPLES / target)


if __name__ == "__main__":
    main()
