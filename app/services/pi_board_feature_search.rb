# frozen_string_literal: true

# Searches the features that can be added to a PI: the open PI-Features of the board by
# number or subject, except those already in the PI.
class PiBoardFeatureSearch
  include Redmine::I18n

  LIMIT = 20
  CANDIDATES = 200

  def initialize(context, pi, scope)
    @context = context
    @pi = pi
    @scope = scope
  end

  # Matching features by issue number, as hashes ready for JSON. Nothing for a blank query.
  def search(query)
    term = PiBoardTaskSearch.term(query)
    return [] if term.empty?

    candidates(term).reject { |feature| @context.pi_of(feature) == @pi.name }
                    .first(LIMIT).map { |feature| result(feature) }
  end

  private

  def candidates(term)
    PiBoardTaskSearch.matching(PiBoardVersion.with(@scope.features.open), term)
                     .preload(:project, custom_values: :custom_field).order(:id).limit(CANDIDATES).to_a
  end

  def result(feature)
    { id: feature.id, subject: feature.subject, project: feature.project.name,
      pi: @context.pi_of(feature).presence || l(:label_pi_board_feature_no_pi),
      lock_version: PiBoardVersion.of(feature) }
  end
end
