require "hexapdf"
require "tempfile"

# ISC-268 — compression best-effort d'un PDF déposé dans My Semisto (parité legacy
# `PdfCompressionJob`, HexaPDF). Un job PAR fichier PDF déposé. On optimise via
# HexaPDF, et on NE remplace le blob QUE si le résultat est VALIDE (ré-ouvrable)
# ET STRICTEMENT plus petit ; sinon on conserve l'original tel quel.
#
# 3 essais (erreurs transitoires de stockage) ; abandon si le document a disparu
# entre-temps (discard). Ne touche jamais un fichier non-PDF.
class PdfCompressionJob < ApplicationJob
  queue_as :default

  retry_on StandardError, attempts: 3
  discard_on ActiveRecord::RecordNotFound

  def perform(training_document_id)
    document = TrainingDocument.find(training_document_id) # discard si disparu
    file = document.file
    return unless file.attached?

    blob = file.blob
    return unless blob.content_type == "application/pdf"

    original_bytes = blob.download
    compressed_bytes = compress(original_bytes)
    return if compressed_bytes.nil? # échec/optimisation non concluante → on garde

    return unless compressed_bytes.bytesize < original_bytes.bytesize

    file.attach(
      io: StringIO.new(compressed_bytes),
      filename: blob.filename.to_s,
      content_type: "application/pdf"
    )
  end

  private

  # Optimise le PDF ; renvoie les octets compressés, ou nil si l'optimisation
  # échoue ou produit un fichier invalide/non ré-ouvrable.
  def compress(bytes)
    output = StringIO.new(+"".b)
    HexaPDF::Document.new(io: StringIO.new(bytes)).write(output, optimize: true, validate: false)
    result = output.string
    return nil if result.empty?

    # Garde-fou : le résultat doit être un PDF ré-ouvrable.
    HexaPDF::Document.new(io: StringIO.new(result)).trailer
    result
  rescue HexaPDF::Error, StandardError => e
    Rails.logger.warn("[PdfCompressionJob] optimisation ignorée : #{e.class}")
    nil
  end
end
