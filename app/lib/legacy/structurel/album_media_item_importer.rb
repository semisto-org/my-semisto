module Legacy
  module Structurel
    # Structurel — `album_media_item` → `Document` (métadonnées) dans le dossier
    # de son album. Le BINAIRE est hors périmètre (C1, ré-attachement depuis
    # LEGACY_STORAGE_ROOT via le mapping active_storage_attachments) : le corps
    # riche consigne tout ce qu'il faut pour le rapatrier.
    #
    # Colonnes legacy consommées :
    #   caption      → titre (fallback « Média #id »)
    #   album_id     → dossier-album (via LegacyRef, FK requise)
    #   media_type / taken_at / width×height / device_make+model / uploaded_by
    #                → lignes de métadonnées du corps
    #   created_at/updated_at → posés sur le recordable à la création
    #
    # NON MAPPÉES : exif_data (jsonb brut — re-dérivable du snapshot, et les
    # champs utiles — appareil, date de prise — sont déjà consignés).
    class AlbumMediaItemImporter < BaseImporter
      def legacy_table = "album_media_items"
      def target_class = Document

      private

      def attributes(_row) = {}

      def build_record(_attrs, row)
        album = resolve!(row, fk_column: "album_id", legacy_table: "albums", legacy_id: row[:album_id])
        return nil unless album

        folder = album.recording
        Recording.compose!(
          bucket: folder.bucket, creator: creator, parent: folder,
          recordable: Document.new(body: body_html(row), **timestamp_attributes(row)),
          title: row[:caption].presence || "Média ##{row[:id]}"
        ).recordable
      end

      def body_html(row)
        device = [ row[:device_make], row[:device_model] ].map { |v| v.to_s.strip }.reject(&:blank?).join(" ")
        dimensions = ("#{row[:width]} × #{row[:height]} px" if row[:width].present? && row[:height].present?)
        Flatten.line("Type", row[:media_type]) +
          Flatten.line("Pris le", row[:taken_at]&.to_date) +
          Flatten.line("Dimensions", dimensions) +
          Flatten.line("Appareil", device) +
          Flatten.line("Déposé par", row[:uploaded_by]) +
          "<p>Binaire à rapatrier (C1, archive legacy).</p>"
      end
    end
  end
end
