# The answer Nova prepares, for the editor of the Mail space.
class MailNovaDraftResource
  def initialize(draft)
    @draft = draft
  end

  def as_json(*) = { id: @draft.id, status: @draft.state, body: @draft.body, sources: @draft.sources }
end
