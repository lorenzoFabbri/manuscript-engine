# Introduction

Three citations sit in this one paragraph, each a Zotero field as zotero.lua writes it, so pandoc puts all three on a single line of the document's XML: the first `<w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> ADDIN ZOTERO_ITEM CSL_CITATION {"citationID":"first","citationItems":[]}   </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:rPr><w:noProof/></w:rPr><w:t>&lt;Do Zotero Refresh: [@first]&gt;</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r>`{=openxml}, the second `<w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> ADDIN ZOTERO_ITEM CSL_CITATION {"citationID":"second","citationItems":[]}   </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:rPr><w:noProof/></w:rPr><w:t>&lt;Do Zotero Refresh: [@second]&gt;</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r>`{=openxml} and the third `<w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> ADDIN ZOTERO_ITEM CSL_CITATION {"citationID":"third","citationItems":[]}   </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:rPr><w:noProof/></w:rPr><w:t>&lt;Do Zotero Refresh: [@third]&gt;</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r>`{=openxml}.

# References {.unnumbered}

::: {#refs}
:::
