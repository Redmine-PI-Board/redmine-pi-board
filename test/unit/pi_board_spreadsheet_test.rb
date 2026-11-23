# frozen_string_literal: true

require_relative '../test_helper'

# PB-508: the rows of a CSV file or of the first sheet of an Excel workbook.
class PiBoardSpreadsheetTest < ActiveSupport::TestCase
  def rows(data, name = 'capacity.csv') = PiBoardSpreadsheet.rows(data, name)

  # A minimal workbook as Excel writes it: shared strings, numbers and an inline string.
  def workbook
    files = {
      '[Content_Types].xml' => '<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>',
      'xl/workbook.xml' => '<?xml version="1.0"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" ' \
                           'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>' \
                           '<sheet name="Simplified" sheetId="1" r:id="rId1"/><sheet name="Other" sheetId="2" r:id="rId2"/></sheets></workbook>',
      'xl/_rels/workbook.xml.rels' => '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' \
                                      '<Relationship Id="rId2" Target="worksheets/sheet2.xml"/>' \
                                      '<Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>',
      'xl/sharedStrings.xml' => '<?xml version="1.0"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">' \
                                '<si><t>Redmine User</t></si><si><t>Capa IT 1</t></si><si><r><t>js</t></r><r><t>mith</t></r></si></sst>',
      'xl/worksheets/sheet1.xml' => '<?xml version="1.0"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>' \
                                    '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row>' \
                                    '<row r="2"><c r="A2" t="s"><v>2</v></c><c r="C2"><v>6.075</v></c></row>' \
                                    '<row r="3"><c r="A3" t="inlineStr"><is><t>dlopper</t></is></c><c r="B3"><v>0</v></c></row>' \
                                    '</sheetData></worksheet>',
      'xl/worksheets/sheet2.xml' => '<?xml version="1.0"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData/></worksheet>'
    }
    Zip::OutputStream.write_buffer { |zip| files.each { |name, body| zip.put_next_entry(name); zip.write(body) } }.string
  end

  def test_csv_with_commas_or_semicolons_and_a_byte_order_mark
    assert_equal [['Redmine User', 'Capa IT 1'], %w[jsmith 6.5]], rows("Redmine User,Capa IT 1\njsmith,6.5\n")
    assert_equal [['Redmine User', 'Capa IT 1'], %w[jsmith 6,5]], rows("﻿Redmine User;Capa IT 1\njsmith;6,5\n")
  end

  def test_csv_in_the_windows_encoding_of_excel
    assert_equal [%w[Name], ['Jürg']], rows("Name\nJ\xFCrg\n".b)
  end

  def test_the_first_sheet_of_a_workbook
    assert_equal [['Redmine User', 'Capa IT 1'], ['jsmith', '', '6.075'], %w[dlopper 0]], rows(workbook, 'capacity.xlsx')
  end

  def test_an_unreadable_file
    assert_raises(PiBoardSpreadsheet::Unreadable) { rows("PK\x03\x04broken".b, 'capacity.xlsx') }
    assert_raises(PiBoardSpreadsheet::Unreadable) { rows('', 'capacity.csv') }
    assert_raises(PiBoardSpreadsheet::Unreadable) { rows("\x00\x81\xFFbinary".b, 'capacity.xlsx') }
    # bytes that are neither UTF-8 nor defined in Windows-1252
    assert_raises(PiBoardSpreadsheet::Unreadable) { rows("Name\nJ\x81rg\n".b, 'capacity.csv') }
  end
end
