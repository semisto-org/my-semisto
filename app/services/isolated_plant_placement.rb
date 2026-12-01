# F1 / #1327 (ISC-1397) — POSER UN PLANT ISOLÉ SUR LA SCÈNE, en un seul endroit.
#
# Un sujet isolé, c'est un `PlantMarker` dont le parent spine est la SCÈNE et
# non un patch (le noyer au milieu du pré). Le geste vivait au corps de
# `Conception::PlantMarkersController#create_isolated` ; la détection de photos
# doit poser EXACTEMENT le même objet — même numérotation, même nom d'espèce
# repris de la palette, même événement d'activité. Recopier les six lignes
# aurait suffi à les faire diverger au premier ajustement de la numérotation.
#
# Ce que la classe NE fait pas : les gardes (`design_recording!`,
# `ensure_editor!`) et la diffusion temps réel restent aux contrôleurs — ce sont
# des affaires de requête, pas de composition.
class IsolatedPlantPlacement
  def initialize(concept_recording:, palette_item:, creator:, x:, y:, action: "created")
    @concept_recording = concept_recording
    @palette_item = palette_item
    @creator = creator
    @x = x
    @y = y
    @action = action
  end

  # → le `Recording` du marqueur composé.
  def call
    marker = PlantMarker.new(
      x: self.class.bounded(@x), y: self.class.bounded(@y),
      number: PlantMarker.next_number_for(@concept_recording.bucket_id),
      species_name: @palette_item.display_name, palette_item_id: @palette_item.id
    )
    recording = Recording.compose!(bucket: @concept_recording.bucket, creator: @creator,
                                   parent: @concept_recording, recordable: marker, title: nil)
    recording.record_event!(actor: @creator, action: @action)
    recording
  end

  def self.bounded(value) = value.to_f.clamp(0.0, 1.0)
end
