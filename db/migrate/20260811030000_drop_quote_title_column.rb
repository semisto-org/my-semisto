class DropQuoteTitleColumn < ActiveRecord::Migration[8.1]
  def change
    # 7b.4-V1.x T3 — le titre d'un recordable vit sur son `Recording` (la spine
    # le délègue : `delegate :title, to: :recording`). Une colonne `title` sur le
    # recordable est donc invisible à la lecture et sa validation de présence
    # échoue toujours. Le titre du devis rejoint la spine, comme partout ailleurs.
    remove_column :quotes, :title, :string
  end
end
