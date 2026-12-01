class AddKindToComments < ActiveRecord::Migration[8.1]
  def change
    # 1100 §4.4/§4.7 — « add internal comments, or reply directly to the
    # original sender » : un commentaire d'un forward est soit interne (le
    # défaut, tous les fils existants), soit une RÉPONSE partie par email à
    # l'expéditeur d'origine (`Comment.kind = internal | reply`).
    add_column :comments, :kind, :string, default: "internal", null: false
  end
end
