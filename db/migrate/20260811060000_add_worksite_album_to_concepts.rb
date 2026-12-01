class AddWorksiteAlbumToConcepts < ActiveRecord::Migration[8.1]
  def change
    # 7b.4-V1.x T8 (ISC-529, D13) — l'album Immich rattaché à la scène : son id,
    # son nom au moment du rattachement, la dernière synchro, et le décalage
    # manuel du calque (quand on déverrouille et qu'on repositionne).
    add_column :concepts, :album, :jsonb, null: false, default: {}
  end
end
