#!/usr/bin/env python3

from lxml import etree
import argparse
import re
import sys
import copy

TEI_NS = "http://www.tei-c.org/ns/1.0"
XML_NS = "http://www.w3.org/XML/1998/namespace"

NSMAP = {None: TEI_NS}

# elements excluded from NLP (xmltokenizer tei profile: exclude_elements),
# flexipipe writeback still wraps their content into <s>/<tok> without annotation
NOT_ANNOTATED = ("gap", "note")

PUNCT_UPOS = {
    "PUNCT",
    "SYM",
}


# --------------------
# HELPERS
# --------------------

def q(tag):
    return f"{{{TEI_NS}}}{tag}"


def localname(tag):
    return etree.QName(tag).localname


def make_xml_id(parent_id, token_id, kind):
    """
    Example:
        w-XX -> parent.w1
    """
    num = re.sub(r"^[a-zA-Z-]+", "", token_id)
    return f"{parent_id}.{kind}{num}"


def is_tokenish(el):
    """token or inline element (name) containing tokens"""
    if not isinstance(el.tag, str):
        return False
    ln = localname(el.tag)
    return ln == "tok" or (ln == "name" and bool(el.xpath(".//*[local-name()='tok']")))


def detach_keep_tail(el):
    """remove element from tree, its tail text stays in place"""
    parent = el.getparent()
    if el.tail:
        prev = el.getprevious()
        if prev is not None:
            prev.tail = (prev.tail or "") + el.tail
        else:
            parent.text = (parent.text or "") + el.tail
    parent.remove(el)


def has_space_after(el):
    """
    Is token followed by whitespace? Looks at the following text in document order,
    lb/cb/pb without break="no" counts as whitespace.
    """
    node = el
    while True:
        if node.tail:
            return node.tail[:1].isspace()
        nxt = node.getnext()
        while nxt is None:
            node = node.getparent()
            if node is None or localname(node.tag) == "p":
                return True
            if node.tail:
                return node.tail[:1].isspace()
            nxt = node.getnext()
        if localname(nxt.tag) in ("lb", "cb", "pb"):
            if nxt.get("break") != "no":
                return True
            node = nxt
            continue
        if nxt.text:
            return nxt.text[:1].isspace()
        return False


def unwrap(el):
    """replace element by its content (text, children, tail stay in place)"""
    parent = el.getparent()
    idx = parent.index(el)
    if el.text:
        prev = el.getprevious()
        if prev is not None:
            prev.tail = (prev.tail or "") + el.text
        else:
            parent.text = (parent.text or "") + el.text
    for i, child in enumerate(list(el)):
        parent.insert(idx + i, child)
    detach_keep_tail(el)


def remove_tokens_in_not_annotated(root):
    """remove <s>/<tok>/<dtok> inside elements that are not annotated (e.g. gap/desc, note)"""
    cond = " or ".join(f"local-name()='{n}'" for n in NOT_ANNOTATED)
    for el in root.xpath(f"//*[{cond}]//*[local-name()='dtok']"):
        el.getparent().remove(el)
    for el in root.xpath(f"//*[{cond}]//*[local-name()='s' or local-name()='tok']"):
        print(f"  [PATCH] Removing {localname(el.tag)} {el.get('id')} from not annotated element {localname(el.xpath(f'ancestor::*[{cond}][1]')[0].tag)}", flush=True)
        unwrap(el)


def reattach_stray_dtoks(root):
    """
    Multiword token crossing a paragraph/sentence boundary: flexipipe writes its <dtok>s
    outside of the <tok> (e.g. after </p>). Move them back into the nearest preceding
    multiword token whose ord range covers them.
    """
    for dtok in root.xpath("//*[local-name()='dtok'][not(parent::*[local-name()='tok'])]"):
        ord_ = dtok.get("ord", "")
        target = None
        cands = dtok.xpath("preceding::*[local-name()='tok'][contains(@ord, '-')][1]")
        if cands and ord_.isdigit():
            lo, _, hi = cands[0].get("ord").partition("-")
            if lo.isdigit() and hi.isdigit() and int(lo) <= int(ord_) <= int(hi):
                target = cands[0]
        if target is None:
            print(f"WARN: removing stray dtok {etree.tostring(dtok, encoding='unicode', with_tail=False)}", flush=True)
            detach_keep_tail(dtok)
            continue
        print(f"  [PATCH] Moving stray dtok ord={ord_} into token {target.get('id')}", flush=True)
        detach_keep_tail(dtok)
        target.append(dtok)


def fix_tokenized_hyphens(root):
    """
    Line-end hyphen (<pc force="weak">) tokenized by flexipipe as a standalone token:
        <pc force="weak"><tok ...>=</tok></pc>             -> <tok force="weak" ...>=</tok> (becomes pc)
        <pc force="weak"><s/><tok ...>=</tok></pc>         -> <s/><tok force="weak" ...>=</tok>
        <pc force="weak"><s><tok ...>=</tok></s></pc>      -> <s><tok force="weak" ...>=</tok></s>
        <pc force="weak"><tok ...>=</tok></pc><tok rpt="1"><lb break="no"/>xx</tok>
                                                           -> <tok ...><pc force="weak">=</pc><lb break="no"/>xx</tok>
    """
    for pc in root.xpath("//*[local-name()='pc'][*[local-name()='tok' or local-name()='s']]"
                         "[not(ancestor::*[local-name()='tok'])]"):
        # sentence milestones inside pc go in front of it
        for s in pc.xpath("./*[local-name()='s'][not(*)]"):
            if (s.text or "").strip():
                continue
            print(f"  [PATCH] Moving sentence milestone {s.get('id')} out of hyphen pc", flush=True)
            detach_keep_tail(s)
            s.tail = None
            pc.addprevious(s)
        children = [c for c in pc if isinstance(c.tag, str)]
        # whole one-token sentence inside pc: <pc force="weak"><s><tok>=</tok></s></pc> -> <s><tok force="weak">=</tok></s>
        if (len(children) == 1 and localname(children[0].tag) == "s" and not (pc.text or "").strip()
                and not (children[0].tail or "").strip()):
            s = children[0]
            s_children = [c for c in s if isinstance(c.tag, str)]
            if (len(s_children) == 1 and localname(s_children[0].tag) == "tok"
                    and not (s.text or "").strip() and not (s_children[0].tail or "").strip()):
                print(f"  [PATCH] Converting tokenized hyphen pc with sentence {s.get('id')} into token {s_children[0].get('id')}", flush=True)
                for k, v in pc.attrib.items():
                    s_children[0].set(k, v)
                s.tail = pc.tail
                pc.addprevious(s)
                pc.getparent().remove(pc)
                continue
        if len(children) != 1 or localname(children[0].tag) != "tok" or (pc.text or "").strip() or (children[0].tail or "").strip():
            print(f"WARN: unexpected content of hyphen pc {xml_to_string_no_attr(pc)}", flush=True)
            continue
        tok = children[0]
        nxt = pc.getnext()
        if nxt is not None and isinstance(nxt.tag, str) and localname(nxt.tag) == "tok" and nxt.get("rpt") and not (pc.tail or "").strip():
            # token split by pc boundary -> one token containing the hyphen
            print(f"  [PATCH] Merging hyphen-split token {tok.get('id')}", flush=True)
            for k, v in tok.attrib.items():
                nxt.set(k, v)
            del nxt.attrib["rpt"]
            nxt.set("hyphmerged", "1")
            pc.text = tok.text
            pc.remove(tok)
            pc.tail = nxt.text
            nxt.text = None
            pc.getparent().remove(pc)
            nxt.insert(0, pc)
            continue
        print(f"  [PATCH] Converting tokenized hyphen pc into token {tok.get('id')}", flush=True)
        for k, v in pc.attrib.items():
            tok.set(k, v)
        tok.tail = pc.tail
        pc.addprevious(tok)
        pc.getparent().remove(pc)


def wrap_orphan_tokens(root):
    """
    Sentences crossing <p> boundary are encoded by TEITOK/flexipipe as an empty <s/>
    milestone followed by bare tokens (and the rest of the sentence at the beginning
    of the next paragraph without any <s>).
    Wrap every run of tokens that is not inside <s> into <s> (reusing the milestone if present).
    Returns list of (s, s_next) pairs - parts of the same sentence split by paragraph boundary.
    """
    links = []
    pending = None  # sentence part that continues in the next paragraph

    def flush(group, milestone, leading, last):
        nonlocal pending
        idx = [i for i, n in enumerate(group) if is_tokenish(n)]
        if not idx:
            if milestone is not None:
                print(f"  [PATCH] Removing empty sentence {milestone.get('id')}", flush=True)
                detach_keep_tail(milestone)
            if last:
                pending = None
            return
        first, last_tok = group[idx[0]], group[idx[-1]]
        if milestone is not None:
            detach_keep_tail(milestone)
            wrapper = milestone
        else:
            wrapper = etree.Element(q("s"))
        print(f"  [PATCH] Wrapping {len(idx)} orphan tokens into sentence {wrapper.get('id')}", flush=True)
        first.addprevious(wrapper)
        tail = last_tok.tail
        last_tok.tail = None
        for n in group[idx[0]:idx[-1] + 1]:
            wrapper.append(n)
        wrapper.tail = tail
        if leading and pending is not None:
            links.append((pending, wrapper))
        elif leading:
            print(f"WARN: orphan tokens at the beginning of paragraph {wrapper.getparent().get(f'{{{XML_NS}}}id')} without preceding sentence", flush=True)
        if last:
            pending = wrapper if (milestone is not None or leading) else None
        else:
            pending = None

    for p in list(root.iter()):
        if not isinstance(p.tag, str):
            continue
        if localname(p.tag) in ("s", "tok") or p.xpath("ancestor::*[local-name()='s' or local-name()='tok']"):
            continue
        children = [c for c in p if isinstance(c.tag, str)]
        if not any(localname(c.tag) == "s" or is_tokenish(c) for c in children):
            continue
        group = []
        milestone = None
        leading = True
        for c in list(p):
            if isinstance(c.tag, str) and localname(c.tag) == "s":
                flush(group, milestone, leading, False)
                group = []
                leading = False
                is_empty = len(c) == 0 and not (c.text or "").strip()
                milestone = c if is_empty else None
                continue
            group.append(c)
        flush(group, milestone, leading, True)
    return links


# --------------------
# TRANSFORM
# --------------------

def transform_text(tree):
    root = tree.getroot()

    # rebuild root with proper TEI namespace
    new_root = etree.Element(q("TEI"), nsmap=NSMAP)

    for k, v in root.attrib.items():
        new_root.attrib[k] = v

    # annotated document id: add .ana suffix
    root_id = new_root.get(f"{{{XML_NS}}}id")
    if root_id and not root_id.endswith(".ana"):
        new_root.set(f"{{{XML_NS}}}id", f"{root_id}.ana")

    for child in root:
        new_root.append(child)

    root = new_root
    tree._setroot(root)

    remove_tokens_in_not_annotated(root)
    reattach_stray_dtoks(root)
    fix_tokenized_hyphens(root)
    s_links = wrap_orphan_tokens(root)

    # convert id -> xml:id
    for el in root.iter():
        if "id" in el.attrib:
            value = el.attrib.pop("id")
            el.set(f"{{{XML_NS}}}id", value)

    # elements containing sentences (p, head, desc, ...) without xml:id get one: {doc_id}.{name}{position in text}
    doc_id = re.sub(r"\.ana$", "", root_id or "")
    existing_ids = {el.get(f"{{{XML_NS}}}id") for el in root.iter() if el.get(f"{{{XML_NS}}}id")}
    name_idx = {}
    for el in root.xpath("//*[local-name()='text']//*"):
      name = localname(el.tag)
      if name in ("s", "tok", "dtok") or el.xpath("ancestor::*[local-name()='s']"):
        continue
      name_idx[name] = name_idx.get(name, 0) + 1
      if el.get(f"{{{XML_NS}}}id") or not el.xpath("./*[local-name()='s']"):
        continue
      new_id = f"{doc_id}.{name}{name_idx[name]}"
      while new_id in existing_ids:
        new_id += "_"
      print(f"  [PATCH] Adding missing id {new_id} to {name}", flush=True)
      el.set(f"{{{XML_NS}}}id", new_id)
      existing_ids.add(new_id)

    for p in root.iter():
      if not isinstance(p.tag, str) or localname(p.tag) in ("s", "tok", "dtok"):
        continue
      if not p.xpath("./*[local-name()='s']"):
        continue
      p_id = p.get(f"{{{XML_NS}}}id")
      print(f"\n[PARAGRAPH] {p_id}",flush=True)
      sentence_idx = 1
      for child in p:

        if localname(child.tag) != "s":
            continue

        child.set(
            f"{{{XML_NS}}}id",
            f"{p_id}.s{sentence_idx}"
        )

        sentence_idx += 1

    # link parts of sentences split by paragraph boundary
    for s_prev, s_next in s_links:
        prev_id = s_prev.get(f"{{{XML_NS}}}id")
        next_id = s_next.get(f"{{{XML_NS}}}id")
        print(f"WARN: sentence {prev_id} overlaps paragraph boundary, continues as {next_id}", flush=True)
        s_prev.set("next", f"#{next_id}")
        s_next.set("prev", f"#{prev_id}")

    for s in list(root.iter()):
      if localname(s.tag) != "s":
        continue
      s_id = s.get(f"{{{XML_NS}}}id")
      print(f"\n[SENTENCE] {s_id}",flush=True)

      # if (pc or lb or ...) is first or last in the token, then put outside the token
            # 1. Move to the left (First child check)
      while True:
        # hyphen at the beginning of token merged from hyphen-split parts (fix_tokenized_hyphens) stays inside
        elem = s.xpath("(.//*[local-name()='tok'][not(@hyphmerged)]/*[local-name()!='dtok'][not(preceding-sibling::node())])[1]")
        if not elem:
          break
        target = elem[0]
        parent = target.getparent()
        print(f"  [PATCH] Moving tei:element() {target.get(f'{{{XML_NS}}}id')} to the left of its parent token", flush=True)
        # If target has a tail, it belongs to the token text remaining inside;
        # whitespace-only tail (input indentation, e.g. <pc force="weak">=</pc>\n  <lb break="no"/>)
        # goes out with the element, otherwise it would block moving out the following lb
        if target.tail and target.tail.strip():
            parent.text = (parent.text or "") + target.tail
            target.tail = None
        parent.addprevious(target)
        # Clean up parent if it became an empty token shell
        if not parent.text and len(parent) == 0:
            parent.getparent().remove(parent)
        print(f"  [PATCH] patched {xml_to_string_no_attr(s)}", flush=True)

      # 2. Move to the right (Last child check)
      while True:
        elem = s.xpath("(.//*[local-name()='tok']/*[local-name()!='dtok'][not(following-sibling::node())])[last()]")
        if not elem:
          break
        target = elem[0]
        parent = target.getparent()
        print(f"  [PATCH] Moving tei:element() {target.get(f'{{{XML_NS}}}id')} to the right of its parent token", flush=True)
        # If target has a tail, that text belongs inside the token before moving the element out
        if target.tail:
            # Shift the tail text into the parent's terminal text or preceding child's tail
            siblings = target.xpath("preceding-sibling::*")
            if siblings:
                siblings[-1].tail = (siblings[-1].tail or "") + target.tail
            else:
                parent.text = (parent.text or "") + target.tail
            target.tail = None
        parent.addnext(target)
        # Clean up parent if it became an empty token shell
        if not parent.text and len(parent) == 0:
            parent.getparent().remove(parent)
        print(f"  [PATCH] patched {xml_to_string_no_attr(s)}", flush=True)
      
      # patch interval tokens (and maybe some others):
      # <tok xml:id="w-10134" ord="1-3">10—1<dtok ord="1" form="10" lemma="10" upos="NUM" xpos="C=-------------" feats="NumForm=Digit|NumType=Card" /><dtok ord="2" form="—" lemma="—" upos="PUNCT" xpos="Z:-------------" /><dtok ord="3" form="1" lemma="1" upos="NUM" xpos="C=-------------" feats="NumForm=Digit|NumType=Card" /></tok>
      # should be converted to:
      # <tok ord="1" lemma="10" upos="NUM" xpos="C=-------------" feats="NumForm=Digit|NumType=Card">10</tok><tok ord="2" lemma="—" upos="PUNCT" xpos="Z:-------------">—</tok><tok ord="3" lemma="1" upos="NUM" xpos="C=-------------" feats="NumForm=Digit|NumType=Card">1</tok>
      # if tok contains dtok children, that is PUNCT
      while token := s.xpath(".//*[local-name()='tok'][*[local-name()='dtok'][@upos='PUNCT' or @upos='SYM']]"):
        tokens = list(token[0].iter())
        print(f"  [PATCH] Splitting token {token[0].get(f'{{{XML_NS}}}id')} into {len(tokens)} tokens", flush=True)
        for tok in tokens:
          if localname(tok.tag) == "dtok":
            new_tok = etree.Element(q("tok"))
            for k, v in tok.attrib.items():
              new_tok.set(k, v)
            new_tok.text = tok.get("form", "")
            ##new_tok.remove("form")
            token[0].addprevious(new_tok)
        if token[0].tail:
          token[0].getprevious().tail = token[0].tail
          token[0].tail = None
        token[0].getparent().remove(token[0])


      token_idx = 1
      # convert tok -> w / pc
      tokens = list(s.iter())
      for tok in tokens:
        token_idx = process_token(tok, s_id, token_idx)
      
      # postprocess patching - move space tailing last token in name element to the name tail element itself
      for name in s.xpath(".//*[local-name()='name']"):
        last_tok = name.xpath(".//*[last()][local-name()='w' or local-name()='pc']")
        if not last_tok:
          continue
        last_tok = last_tok[0]
        if last_tok.tail and last_tok.tail.strip() == "":
          print(f"  [PATCH] Moving tail space from token {last_tok.get(f'{{{XML_NS}}}id')} to name {name.get(f'{{{XML_NS}}}id')}", flush=True)
          print(f"  [PATCH] patching {xml_to_string_no_attr(s)}", flush=True)
          name.tail = (name.tail or "") + last_tok.tail
          last_tok.tail = None
          print(f"  [PATCH] patched {xml_to_string_no_attr(s)}", flush=True)

    # remove helper attrs
    for el in root.iter():

        for attr in ["form", "text", "cont", "rpt"]:
            if attr in el.attrib:
                del el.attrib[attr]
    root.attrib.pop('xmlnsoff', None)
    etree.cleanup_namespaces(tree)
    return tree

def process_token(tok, s_id, token_idx):
    if localname(tok.tag) != "tok" and localname(tok.tag) != "dtok":
        return token_idx
    upos = tok.get("upos", "")
    form = tok.get("form", "") or (tok.text or "")
    old_tag = localname(tok.tag)
    # tokenized line-end hyphen (<pc force="weak">) stays pc
    new_tag = "pc" if upos in PUNCT_UPOS or tok.get("force") else "w"
    tok.tag = q(new_tag)
    # transfer attributes
    attrs = {}
    upos = tok.get("upos", "")
    if upos:
          attrs["msd"] = f"UPosTag={upos}"
    for k, v in tok.attrib.items():
         if k == "ord":
              continue
         if k == "misc":
              if "SpaceAfter=No" in v.split("|"):
                  attrs["join"] = "right"
              continue
         if k == "upos":
              continue
         if k == "xpos":
              attrs["pos"] = v
              continue
         if k == "feats":
              attrs["msd"] = (f"UPosTag={upos}|" if upos else "") + v
              continue
         if k == f"{{{XML_NS}}}id":
              continue
         if k == "form":
              if old_tag == "dtok":
                attrs["norm"] = v
              continue
         if k == "lemma":
              attrs["lemma"] = v
              continue
         if k == "hyphmerged":
              continue
         if k == "force":
              attrs["force"] = v
              continue
         print (f"WARN: Unhandled attribute {k}={v} in token {token_idx} of sentence {s_id}", flush=True)
    tok.attrib.clear()
    # dtok (part of contraction) has no own surface form -> no join
    if old_tag == "tok" and not has_space_after(tok):
      attrs["join"] = "right"
    elif old_tag == "dtok":
      attrs.pop("join", None)
    for k, v in attrs.items():
        tok.set(k, v)
    tok.set(f"{{{XML_NS}}}id", f"{s_id}.w{token_idx}")
      
    token_idx += 1
    return token_idx


def patch_header(tree):
    root = tree.getroot()
    for remove in root.xpath("//*[local-name()='change' and @who='flexipipe']"):
        parent = remove.getparent()
        if parent is not None:
            print(f"Removing change element with id: {etree.tostring(remove, encoding='unicode')}", flush=True)
            parent.remove(remove)
            while parent is not None and len(parent) == 0:
                remove = parent
                name = localname(remove.tag)
                parent = remove.getparent()
                if parent is not None:
                    print(f"Removing change element with id: {etree.tostring(remove, encoding='unicode')}", flush=True)
                    parent.remove(remove)
                    if name == "teiHeader":
                        break
    return tree


def move_first_child_out(el):
  """move first child (without preceding text) in front of its parent, its tail (token text) stays inside"""
  parent = el.getparent()
  if el.tail:
    parent.text = el.tail + (parent.text or "")
    el.tail = None
  parent.addprevious(el)


def patch_text(tree):
  root = tree.getroot()
  # move child pc outside token if it is at the first position
  for pc in root.xpath("//*[local-name()='pc']/*[1][local-name()='pc'][not(preceding-sibling::node())]"):
    move_first_child_out(pc)
  # remove whitespace-only text inside token (indentation of input, e.g. <pc force="weak">-</pc>\n  <lb break="no"/>)
  for tok in root.xpath("//*[local-name()='w' or local-name()='pc'][*]"):
    if tok.text is not None and not tok.text.strip():
      print(f"  [PATCH] Removing whitespace inside token {tok.get(f'{{{XML_NS}}}id')}", flush=True)
      tok.text = None
    for child in tok:
      if child.tail is not None and not child.tail.strip():
        print(f"  [PATCH] Removing whitespace inside token {tok.get(f'{{{XML_NS}}}id')}", flush=True)
        child.tail = None
  changed = 1
  while(changed):
    changed = 0
    for xb in ('pb', 'cb', 'lb'):
      for el in root.xpath(f"//*[local-name()='pc']/*[1][local-name()='{xb}'][not(preceding-sibling::node())]"):
        move_first_child_out(el)
        changed = 1
  # name without any word (e.g. only punctuation) is not a named entity - keep its content only
  # only names inside sentences (named entities), not e.g. <name> in teiHeader
  for name in root.xpath("//*[local-name()='s']//*[local-name()='name'][not(.//*[local-name()='w'])]"):
    print(f"  [PATCH] Removing name without words {xml_to_string_no_attr(name)}", flush=True)
    unwrap(name)
  return tree
# --------------------
# IO
# --------------------

def load_xml(path=None):

    parser = etree.XMLParser(remove_blank_text=False)

    if path:
        return etree.parse(path, parser)

    return etree.parse(sys.stdin.buffer, parser)


def write_xml(tree, path=None):

    if path:
        tree.write(
            path,
            encoding="utf-8",
            pretty_print=True,
            xml_declaration=True,
        )
        return

    output = etree.tostring(
        tree,
        encoding="utf-8",
        pretty_print=True,
        xml_declaration=True,
    )

    sys.stdout.buffer.write(output)


def xml_to_string_no_attr(elem):
    e = copy.deepcopy(elem)
    e.attrib.clear()
    for ch in e.iter():
        ch.attrib.clear()
    return etree.tostring(e, encoding="utf-8", xml_declaration=False).decode("utf-8")


# --------------------
# CLI
# --------------------

def parse_args():

    parser = argparse.ArgumentParser(
        description="Convert TEITOK format to PressMint TEI XML."
    )

    parser.add_argument(
        "-i",
        "--input",
        help="Input XML file (default: stdin)"
    )

    parser.add_argument(
        "-o",
        "--output",
        help="Output XML file (default: stdout)"
    )

    return parser.parse_args()


# --------------------
# MAIN
# --------------------

def main():

    args = parse_args()

    tree = load_xml(args.input)

    tree = transform_text(tree)
    tree = patch_text(tree)
    tree = patch_header(tree)

    write_xml(tree, args.output)


# --------------------
# ENTRY POINT
# --------------------

if __name__ == "__main__":
    main()