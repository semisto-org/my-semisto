# #1160 — LA NOUVELLE VERSION D'UN DEVIS. Une écriture, deux portes.
#
# Le geste vivait dans `Conceptio::QuotesController#new_version` ; l'API ne
# l'avait pas du tout, et un client qui aurait voulu réviser une offre n'avait
# que la réécriture du devis envoyé — précisément ce que `Quote#editable?`
# interdit. Ici : version + 1 en brouillon, lignes recopiées DANS L'ORDRE, même
# titre de recording. Le devis d'origine reste intact.
#
# Sœurs : `QuoteAcceptance` et `QuoteDispatch` (même patron).
class QuoteVersioning
  def self.call(recording, actor:) = new(recording, actor: actor).call

  def initialize(recording, actor:)
    @recording = recording
    @source = recording.recordable
    @actor = actor
  end

  # Rend le RECORDING de la nouvelle version — c'est lui que les deux portes
  # manipulent ensuite (redirection à l'écran, sérialisation à l'API).
  def call
    design = @recording.bucket
    quote = Quote.new(@source.next_version_attributes)
    version = Recording.compose!(bucket: design, creator: @actor, recordable: quote,
                                 title: @recording.title)
    @source.lines.each_with_index do |line, index|
      Recording.compose!(bucket: design, creator: @actor, parent: version,
                         recordable: QuoteLine.new(description: line.description, quantity: line.quantity,
                                                   unit: line.unit, unit_price_cents: line.unit_price_cents,
                                                   position: index),
                         title: line.description)
    end
    version
  end
end
