# Overleaf and local latexmk: compile UTF-8 Chinese with XeLaTeX.
$pdf_mode = 5;
$xelatex = 'xelatex -interaction=nonstopmode -file-line-error -halt-on-error %O %S';
$max_repeat = 5;
