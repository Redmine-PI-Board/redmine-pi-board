# frozen_string_literal: true

# Listening boards without a websocket: what PiBoardOpenBoards knows of a PiBoardChannel, and the messages it got.
module PiBoardAudienceSupport
  CHANGED = { changed: true }.freeze

  Listener = Struct.new(:current_user, :project, :view_params, :session_token, :messages, :audience, :rights) do
    def script_name = ''
    def locale(user) = user.language.presence || 'en'
    def deliver(message) = messages << message

    # Each board is another one, also of the same user.
    def hash = object_id.hash
    def eql?(other) = equal?(other)
  end

  def listening_board(user, project, params = {})
    params = ActionController::Parameters.new({ pi: PiBoardBacklogBoard::PI, lanes: 'teams' }.merge(params))
    Listener.new(user, project, params, 'token', []).tap { |board| PiBoardOpenBoards.listen(board) }
  end

  # As when the boards of a project hear of a change.
  def tell(project)
    PiBoardOpenBoards.instance_variable_get(:@changed) << project.id
    PiBoardOpenBoards.tell_of_changes
  end

  def forget_boards
    PiBoardOpenBoards.instance_variable_get(:@boards).clear
    PiBoardOpenBoards.instance_variable_get(:@changed).clear
  end

  # The cards a message brings.
  def sent_cards(message)
    JSON.parse(message[:answer])['parts'].select { |name, _| name.start_with?('card-') }.values
  end
end
