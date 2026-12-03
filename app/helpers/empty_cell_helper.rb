# What a cell shows when there is nothing in it: a short dash to the eye, and
# words to a screen reader, which would otherwise say « tiret » or nothing at
# all. The words depend on WHY the cell is empty: `:not_provided` (« non
# renseigné », the default), `:not_applicable` (« sans objet », the field means
# nothing for this row), `:no_record` (« pas de fiche »). A string is read as is.
#
# The React twin is `<Empty />` (frontend/src/ui/Empty.tsx): same structure (the
# dash hidden from screen readers, the words in sr-only), same labels. The tint
# is each side's own: text-loam-300 in the v1 tables, text-loam-400 in v2.
module EmptyCellHelper
  def empty_cell(label = :not_provided, class_name: "text-loam-300")
    words = label.is_a?(Symbol) ? t("shared.empty_cells.#{label}") : label
    tag.span(class: class_name) do
      tag.span("–", aria: { hidden: true }) + tag.span(words, class: "sr-only")
    end
  end
end
