# frozen_string_literal: true

# Reads the Ruby code of the PI Board plugin and writes the class level of the
# LikeC4 model from it:
#
#   model/generated-components.c4  one element per class of app/ and lib/, in
#                                  its layer, described by the class's own comment
#   model/generated-relations.c4   which class references which (constants in
#                                  code, never in comments or strings), and which
#                                  of Redmine's models each class names
#
#   ruby architecture/tools/class_refs.rb [PLUGIN_PATH]                     regenerate both files
#   ruby architecture/tools/class_refs.rb --check [PLUGIN_PATH]             check the layer rules
#   ruby architecture/tools/class_refs.rb --verify-generated [PLUGIN_PATH]  check that both files match the code
#
# PLUGIN_PATH defaults to the repository, the folder above architecture/.
# Only Ruby's standard library is used; Ripper is Ruby's own lexer, so comments,
# strings and heredocs are recognised exactly as Ruby reads them.

require 'ripper'
require 'pathname'

module ClassRefs
  ROOT = Pathname(__dir__).parent.expand_path
  DEFAULT_PLUGIN = ROOT.parent
  OUTPUTS = %w[model/generated-components.c4 model/generated-relations.c4].freeze

  PIBOARD = 'redmine.piboard'
  CORE = 'redmine.core'

  # The layers of app/services, exactly as docs/developers.md ("Main services")
  # groups them (Settings and Permissions are part of the board context). A new
  # class must be put into one here, or generating fails.
  SERVICE_LAYERS = {
    'context' => %w[PiBoardContext PiBoardCalendar PiBoardTeams PiBoardFieldValues
                    PiBoardSettings PiBoardSettingsCheck PiBoardPermissions],
    'grid' => %w[PiBoardView PiBoardSnapshot PiBoardCard PiBoardCardContext PiBoardGrid PiBoardScope PiBoardCardFilter PiBoardLaneFilter],
    'load' => %w[PiBoardLoads PiBoardCapacities PiBoardAbsences PiBoardHolidays
                 PiBoardCapacityImport PiBoardCapacityTemplate PiBoardSpreadsheet],
    'forecast' => %w[PiBoardForecast PiBoardDependencies PiBoardDependencyLevels],
    'panels' => %w[PiBoardPlanCheck PiBoardBacklog PiBoardFeatures PiBoardBreakdown PiBoardSpillovers
                   PiBoardSummary PiBoardMilestones PiBoardFeatureSearch PiBoardTaskSearch],
    'write' => %w[PiBoardIssueUpdater PiBoardRanking PiBoardTaskCreator PiBoardFeatureCreator PiBoardIssueBuilder
                  PiBoardDependencyUpdater PiBoardFollowUp PiBoardDays PiBoardPlanner PiBoardFixProposals
                  PiBoardPlanProposals PiBoardVersion PiBoardConflict],
    'data' => %w[PiBoardData PiBoardCardData PiBoardFeatureData PiBoardFindingData PiBoardTexts PiBoardUrls PiBoardTags
                 PiBoardIssueEstimates],
    'state' => %w[PiBoardState PiBoardStateStore PiBoardStateKey PiBoardChecks PiBoardKept
                  PiBoardParts PiBoardFilteredParts PiBoardCache],
    'live' => %w[PiBoardLiveUpdates PiBoardOpenBoards PiBoardAudience PiBoardRights PiBoardCable]
  }.freeze

  # The other folders: every class in them belongs to one container.
  FOLDER_CONTAINERS = {
    'app/controllers' => 'controllers', 'app/helpers' => 'controllers', 'app/models' => 'tables',
    'app/channels' => 'cable', 'lib' => 'hooks'
  }.freeze

  # Redmine's (and Rails') constants the plugin names, and the element of the
  # model that stands for them (below redmine.core unless the name has a dot).
  REDMINE = {
    'Issue' => 'issue', 'IssueRelation' => 'relation', 'Version' => 'version',
    'IssueCustomField' => 'custom_fields', 'CustomField' => 'custom_fields', 'CustomValue' => 'custom_fields',
    'VersionCustomField' => 'custom_fields', 'UserCustomField' => 'custom_fields',
    'User' => 'people', 'Principal' => 'people', 'Group' => 'people', 'Member' => 'people', 'Role' => 'people',
    'Project' => 'project', 'Tracker' => 'trackers', 'IssueStatus' => 'trackers', 'IssuePriority' => 'trackers',
    'Setting' => 'settings', 'ActionCable' => 'action_cable',
    'AdditionalTags' => 'redmine.additional_tags'
  }.freeze
  # Receiver.method pairs that name a part of Redmine without a constant of its own.
  REDMINE_MEMBERS = { %w[Rails cache] => 'cache' }.freeze

  # Rule a: the classes allowed to save, update or destroy Redmine's issues and relations.
  WRITE_PATH = %w[PiBoardIssueUpdater PiBoardTaskCreator PiBoardFeatureCreator PiBoardFollowUp
                  PiBoardDependencyUpdater PiBoardIssueBuilder].freeze
  WRITE_METHODS = %w[save save! update update! destroy destroy! delete update_column update_columns
                     update_all delete_all update_attribute toggle! increment! decrement! touch].freeze
  WRITE_CALL = /([@:\w]+(?:\([^()]*\))?(?:\.\w+[!?]?(?:\([^()]*\))?)*)\.(#{Regexp.union(WRITE_METHODS).source})(?![\w!?])/
  # A receiver counts as an issue or relation when it names Issue or IssueRelation
  # or when one of its words is how the code names issues: Ruby has no static
  # types, so this is a naming convention, not a proof (README.md, "The layer check").
  ISSUE_WORDS = /\A(?:issues?|relations?|tasks?|features?|cards?|absences?|originals?|follow_ups?|predecessors?|successors?|parents?|Issue|IssueRelation)\z/
  # Rule c: what a class in these folders is called in a violation.
  CONTROLLER_RULE = { 'app/controllers/' => 'controller', 'app/services/' => 'service' }.freeze

  # Tokens that are not code, and tokens whose text is not code.
  SKIPPED_TOKENS = [:on_sp, :on_ignored_nl, :on_comment, :on_embdoc, :on_embdoc_beg, :on_embdoc_end].freeze
  TEXT_TOKENS = [:on_comment, :on_tstring_content, :on_embdoc, :on_embdoc_beg, :on_embdoc_end, :on_heredoc_end].freeze
  NOT_AN_ASSIGNMENT = [:on_period, :on_op].freeze

  # One Ruby file: its class, the constants it names (with lines), the Constant.method
  # calls it makes (with lines) and its code without comments and string contents.
  SourceFile = Struct.new(:path, :owner, :superclass, :refs, :calls, :code_lines, :comment, keyword_init: true)

  # Walks the code tokens of one file and sorts each constant into the class the
  # file defines, its superclass, a constant of its own or a reference.
  class Scan
    attr_reader :owner, :superclass, :refs, :calls

    def initialize(tokens)
      @tokens = tokens
      @local = []
      @refs = Hash.new { |h, k| h[k] = [] }
      @calls = Hash.new { |h, k| h[k] = [] }
      tokens.each_index { |i| visit(i) if tokens[i][1] == :on_const }
      @refs.reject! { |name, _| @local.include?(name) || name == @owner }
    end

    private

    def kind?(index, type, text = nil)
      token = index.negative? ? nil : @tokens[index]
      token && token[1] == type && (text.nil? || token[2] == text)
    end

    def visit(index)
      text = @tokens[index][2]
      return define(index, text) if kind?(index - 1, :on_kw, 'class') || kind?(index - 1, :on_kw, 'module')
      return if kind?(index - 1, :on_symbeg)                                  # :Foo
      return if kind?(index - 1, :on_op, '::') && kind?(index - 2, :on_const) # A::B: only A counts
      return define(index, text) if assignment?(index)                        # Change = Data.define(...)

      line = @tokens[index][0][0]
      @refs[text] << line
      @calls[[text, @tokens[index + 2][2]]] << line if kind?(index + 1, :on_period) && kind?(index + 2, :on_ident)
    end

    def define(index, text)
      @owner ? @local << text : @owner = text
      @superclass = @tokens[index + 2][2] if @owner == text && kind?(index + 1, :on_op, '<') && kind?(index + 2, :on_const)
    end

    def assignment?(index)
      kind?(index + 1, :on_op, '=') && (index.zero? || !NOT_AN_ASSIGNMENT.include?(@tokens[index - 1][1]))
    end
  end

  module_function

  def parse(root, path)
    source = File.read(path)
    tokens = Ripper.lex(source)
    scan = Scan.new(tokens.reject { |token| SKIPPED_TOKENS.include?(token[1]) })
    code = tokens.map { |(_pos, type, text, _state)| TEXT_TOKENS.include?(type) ? text.gsub(/[^\n]/, ' ') : text }.join
    SourceFile.new(path: Pathname(path).relative_path_from(root).to_s, owner: scan.owner, superclass: scan.superclass,
                   refs: scan.refs, calls: scan.calls, code_lines: code.lines, comment: class_comment(source))
  end

  # The comment block right above the first class or module of a file.
  def class_comment(source)
    lines = source.lines
    index = lines.index { |l| l.match?(/\A(class |module |\w+ = Data\.define)/) } or return ''
    block = []
    (index - 1).downto(0) do |i|
      break unless lines[i].start_with?('#')

      block.unshift(lines[i].sub(/\A# ?/, '').rstrip)
    end
    block.join("\n").strip
  end

  def files(plugin)
    Dir.glob(%w[app/**/*.rb lib/**/*.rb], base: plugin).sort.map { |rel| parse(plugin, plugin + rel) }
  end

  def container_of(file)
    folder = FOLDER_CONTAINERS.keys.find { |f| file.path.start_with?("#{f}/") }
    return FOLDER_CONTAINERS[folder] if folder
    return SERVICE_LAYERS.find { |_, classes| classes.include?(file.owner) }&.first if file.path.start_with?('app/services/')

    nil
  end

  def redmine_fqn(name)
    name.include?('.') ? name : "#{CORE}.#{name}"
  end

  def fqn(file)
    "#{PIBOARD}.#{container_of(file)}.#{file.owner}"
  end

  # --- generating -----------------------------------------------------------

  def str(text)
    "'#{text.gsub('\\', '\\\\\\\\').gsub("'", "\\\\'")}'"
  end

  # The first sentence of a comment, cut to 150 characters (LikeC4's summary).
  def summary(comment)
    flat = comment.gsub(/\s+/, ' ').strip
    sentence = flat[/\A.*?\.(?=\s|\z)/] || flat
    return sentence if sentence.length <= 150

    "#{sentence[0, 147].sub(/\s+\S*\z/, '')}…"
  end

  def header(what)
    "// GENERATED by tools/class_refs.rb from the plugin's code -- do not edit.\n" \
      "// #{what}\n// Regenerate: ruby architecture/tools/class_refs.rb (architecture/README.md).\n\n"
  end

  def components(list)
    out = +header('Level 3: one element per class of app/ and lib/, described by its own comment.')
    out << "model {\n"
    list.group_by { |f| container_of(f) }.sort.each do |container, classes|
      out << "  extend #{PIBOARD}.#{container} {\n"
      classes.sort_by(&:owner).each do |f|
        out << "    #{f.owner} = rubyclass #{str(f.owner)} {\n"
        out << "      technology #{str("Ruby · #{f.path}")}\n"
        out << "      summary #{str(summary(f.comment))}\n" unless f.comment.empty?
        out << "      description #{str(f.comment)}\n" unless f.comment.empty?
        out << "    }\n"
      end
      out << "  }\n"
    end
    out << "}\n"
  end

  # [source fqn, target fqn, kind, evidence] of every reference, sorted.
  def relations(list)
    by_owner = list.group_by(&:owner).transform_values(&:first)
    rels = Hash.new { |h, k| h[k] = [] }
    list.each do |f|
      edges(f, by_owner).each { |key, lines| rels[key].concat(lines.map { |l| "#{f.path}:#{l}" }) }
    end
    rels.sort.map { |(src, dst, kind), where| [src, dst, kind, where.uniq] }
  end

  # [[source fqn, target fqn, kind], lines] of one file: the classes and the parts of Redmine it names.
  def edges(file, by_owner)
    refs = file.refs.filter_map do |name, lines|
      target = target_of(name, by_owner)
      [[fqn(file), target, name == file.superclass ? 'inherits' : 'uses'], lines] if target
    end
    calls = file.calls.filter_map do |pair, lines|
      [[fqn(file), redmine_fqn(REDMINE_MEMBERS[pair]), 'uses'], lines] if REDMINE_MEMBERS[pair]
    end
    refs + calls
  end

  def target_of(name, by_owner)
    return fqn(by_owner[name]) if by_owner[name]

    redmine_fqn(REDMINE[name]) if REDMINE[name]
  end

  def relations_file(rels)
    out = +header('Level 3: which class names which (constant references in code, not comments or strings).')
    out << "model {\n"
    rels.each do |src, dst, kind, where|
      # No title: the kind says it (legend), and labels on 200 arrows would hide the boxes.
      lines = where.first(6).map { |w| w.sub(/\A.*\//, '') }.join(', ') + (where.size > 6 ? ", … (#{where.size} places)" : '')
      out << "  #{src} -[#{kind}]-> #{dst} {\n    description #{str("Named in #{lines}")}\n  }\n"
    end
    out << "}\n"
  end

  # Every class of the plugin; stops when one has no layer, so the model cannot fall behind the code.
  def mapped_files(plugin)
    list = files(plugin)
    unmapped = list.reject { |f| f.owner && container_of(f) }
    return list if unmapped.empty?

    abort "No layer for: #{unmapped.map { |f| "#{f.owner || '?'} (#{f.path})" }.join(', ')}\n" \
          'Add each to SERVICE_LAYERS in architecture/tools/class_refs.rb, as docs/developers.md "Main services" groups it.'
  end

  def outputs(list, rels)
    OUTPUTS.zip([components(list), relations_file(rels)]).to_h
  end

  def generate(plugin)
    list = mapped_files(plugin)
    rels = relations(list)
    outputs(list, rels).each { |name, text| File.write(ROOT + name, text) }
    puts "#{list.size} classes, #{rels.size} relations " \
         "(#{rels.count { |r| !r[1].start_with?(PIBOARD) }} to Redmine) written to model/generated-*.c4"
  end

  # The pipeline's guard against a stale model: true when both generated files match the code.
  def verify_generated(plugin)
    list = mapped_files(plugin)
    stale = outputs(list, relations(list)).reject { |name, text| (ROOT + name).file? && (ROOT + name).read == text }.keys
    if stale.empty?
      puts 'ok: the generated files match the code'
      return true
    end
    puts "Out of date: #{stale.map { |name| "architecture/#{name}" }.join(', ')}"
    puts 'The code changed since the model was generated: run ruby architecture/tools/class_refs.rb and commit the result.'
    false
  end

  # --- checking -------------------------------------------------------------

  def check(plugin, verbose: false)
    list = files(plugin)
    violations, unchecked = write_violations(list)
    violations += settings_violations(plugin, list) + controller_violations(list)
    if verbose
      puts 'Write calls on receivers that are not issues by name (own tables, hashes), not checked by rule a:'
      unchecked.each { |u| puts "  #{u}" }
    end
    puts violations.empty? ? 'ok' : "#{violations.size} layer rule violation(s):"
    violations.each { |v| puts "  #{v}" }
    violations.empty?
  end

  # a. Issues and relations are saved only by the write path.
  def write_violations(list)
    violations = []
    unchecked = []
    list.reject { |f| WRITE_PATH.include?(f.owner) }.each do |f|
      f.code_lines.each_with_index do |line, i|
        line.scan(WRITE_CALL) do |receiver, method|
          where = "#{f.path}:#{i + 1}  #{receiver}.#{method}"
          if receiver.scan(/[A-Za-z_]\w*/).any? { |w| w.match?(ISSUE_WORDS) }
            violations << "a. issue or relation written outside the write path: #{where}"
          else
            unchecked << where
          end
        end
      end
    end
    [violations, unchecked]
  end

  # b. Only PiBoardSettings reads the stored settings, in Ruby and in the views.
  def settings_violations(plugin, list)
    in_ruby = list.reject { |f| f.owner == 'PiBoardSettings' }.flat_map do |f|
      f.calls.select { |(recv, member), _| recv == 'Setting' && member.start_with?('plugin_redmine_pi_board') }
             .values.flatten.map { |l| "b. stored settings read outside PiBoardSettings: #{f.path}:#{l}" }
    end
    in_views = Dir.glob('app/views/**/*.erb', base: plugin).sort.flat_map do |rel|
      File.readlines(plugin + rel).each_with_index
          .select { |line, _| line.gsub(/<%#.*?%>/, '').include?('Setting.plugin_redmine_pi_board') }
          .map { |_, i| "b. stored settings read in a view: #{rel}:#{i + 1}" }
    end
    in_ruby + in_views
  end

  # c. Controllers do not reference each other; services do not reference controllers.
  def controller_violations(list)
    controllers = list.select { |f| f.path.start_with?('app/controllers/') }.map(&:owner)
    list.flat_map do |f|
      kind = CONTROLLER_RULE.find { |folder, _| f.path.start_with?(folder) }&.last
      kind ? controller_refs(f, controllers).map { |name, l| "c. #{kind} #{f.owner} references controller #{name}: #{f.path}:#{l}" } : []
    end
  end

  # [controller, line] of every controller a file names, its superclass excepted.
  def controller_refs(file, controllers)
    file.refs.select { |name, _| controllers.include?(name) && name != file.superclass }
        .flat_map { |name, lines| lines.map { |l| [name, l] } }
  end
end

args = ARGV.reject { |a| a.start_with?('--') }
plugin = args.first ? Pathname(args.first).expand_path : ClassRefs::DEFAULT_PLUGIN
abort "Not a plugin folder (no init.rb): #{plugin}" unless (plugin + 'init.rb').file?
if ARGV.include?('--check')
  exit ClassRefs.check(plugin, verbose: ARGV.include?('--verbose'))
elsif ARGV.include?('--verify-generated')
  exit ClassRefs.verify_generated(plugin)
else
  ClassRefs.generate(plugin)
end
