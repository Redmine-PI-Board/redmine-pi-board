# frozen_string_literal: true

require 'csv'
require 'zip'

# Reads the rows of an uploaded spreadsheet: a CSV file or the first sheet
# of an Excel workbook (.xlsx). Only libraries that Redmine already ships are used:
# csv for CSV, rubyzip and nokogiri for the zipped XML of a workbook. Every cell
# becomes a string ("" for an empty one); numbers keep their digits as written in
# the file, without a thousands separator.
class PiBoardSpreadsheet
  class Unreadable < StandardError; end

  XLSX = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
  RELATIONS = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
  MAX_ROWS = 1000
  MAX_XML = 20 * 1024 * 1024 # bytes of one unpacked part, against zip bombs

  def self.rows(data, filename)
    zipped = data.byteslice(0, 2) == 'PK'
    raise Unreadable if !zipped && filename.to_s.downcase.end_with?('.xlsx')

    rows = zipped ? xlsx_rows(data) : csv_rows(data)
    raise Unreadable if rows.empty?

    rows.first(MAX_ROWS)
  rescue CSV::MalformedCSVError, Zip::Error, Nokogiri::XML::SyntaxError, ArgumentError, EncodingError
    raise Unreadable
  end

  # CSV as Excel saves it: UTF-8 (with or without BOM) or Windows-1252, separated
  # by commas or, in many European locales, semicolons.
  def self.csv_rows(data)
    text = data.dup.force_encoding('UTF-8').delete_prefix("\uFEFF")
    text = data.dup.force_encoding('Windows-1252').encode('UTF-8') unless text.valid_encoding?
    separator = text.lines.first.to_s.count(';') > text.lines.first.to_s.count(',') ? ';' : ','
    CSV.parse(text, col_sep: separator).map { |row| row.map(&:to_s) }
  end

  def self.xlsx_rows(data)
    rows = nil
    Zip::File.open_buffer(StringIO.new(data)) do |zip|
      strings = shared_strings(zip)
      sheet = xml(zip, first_sheet_path(zip))
      rows = sheet.xpath('//x:sheetData/x:row', 'x' => XLSX).map do |row|
        row.xpath('x:c', 'x' => XLSX).each_with_object([]) do |cell, values|
          index = column_index(cell['r'])
          values[index.negative? ? values.size : index] = cell_value(cell, strings)
        end.map(&:to_s)
      end
    end
    rows
  end

  def self.first_sheet_path(zip)
    workbook = xml(zip, 'xl/workbook.xml')
    id = workbook.at_xpath('//x:sheets/x:sheet', 'x' => XLSX)&.attribute_with_ns('id', RELATIONS)&.value
    relations = xml(zip, 'xl/_rels/workbook.xml.rels')
    target = relations.root.element_children.find { |relation| relation['Id'] == id }&.[]('Target')
    raise Unreadable unless target

    target.start_with?('/') ? target.delete_prefix('/') : "xl/#{target}"
  end

  def self.shared_strings(zip)
    return [] unless zip.find_entry('xl/sharedStrings.xml')

    xml(zip, 'xl/sharedStrings.xml').xpath('//x:si', 'x' => XLSX).map do |item|
      item.xpath('.//x:t', 'x' => XLSX).map(&:text).join
    end
  end

  def self.cell_value(cell, strings)
    case cell['t']
    when 's' then strings[cell.at_xpath('x:v', 'x' => XLSX)&.text.to_i].to_s
    when 'inlineStr' then cell.xpath('.//x:t', 'x' => XLSX).map(&:text).join
    else cell.at_xpath('x:v', 'x' => XLSX)&.text.to_s
    end
  end

  # "C7" -> 2
  def self.column_index(reference)
    reference.to_s[/\A[A-Z]+/].to_s.each_char.reduce(0) { |sum, char| (sum * 26) + char.ord - 64 } - 1
  end

  def self.xml(zip, path)
    entry = zip.find_entry(path) or raise Unreadable
    raise Unreadable if entry.size > MAX_XML

    Nokogiri::XML(entry.get_input_stream.read) { |config| config.strict.nonet }
  end

  private_class_method :csv_rows, :xlsx_rows, :first_sheet_path, :shared_strings, :cell_value, :column_index, :xml
end
