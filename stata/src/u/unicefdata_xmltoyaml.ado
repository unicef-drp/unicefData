*******************************************************************************
* unicefdata_xmltoyaml
*! v 2.2.0   12Dec2026               by Joao Pedro Azevedo (UNICEF)
* Generic XML to YAML parser for SDMX data structures
* Supports both Python (preferred) and pure Stata (fallback) parsers
* Added FALLBACKSEQUENCESOUT option for generating fallback sequences
* Added ENRICHDATAFLOWS option for indicator metadata
* v2.2.0: its four helpers are subprograms of this file (#455), moved in
*         verbatim: _xmltoyaml_get_schema, _xmltoyaml_parse,
*         _xmltoyaml_parse_python, _xmltoyaml_parse_stata. Only this file
*         called them. _xmltoyaml_parse_lines stays a separate file:
*         DET-36 reads it by path to compare its Mata helpers with
*         unicefdata_sync's.
* v2.1.0: when the size switch picks Python and it fails, the failure is
*         reported (r(python_rc)) before the Stata parser takes over; it
*         used to say "Python not available" whatever the cause (#225)
*******************************************************************************

/*
DESCRIPTION:
    A generic XML parser that converts SDMX XML structures to YAML files.
    Uses a schema registry to define XML element paths and YAML field mappings
    for different database types (dataflows, codelists, countries, etc.)
    
    By default, a file over 500 KB goes to Python, and one Python cannot
    parse falls back to pure Stata; the Python failure is reported first.
    
SUPPORTED TYPES:
    dataflows   - SDMX dataflow definitions
    codelists   - Generic codelist items
    countries   - Country codes (CL_COUNTRY)
    regions     - Regional codes (CL_WORLD_REGIONS)
    dimensions  - DSD dimension definitions
    attributes  - DSD attribute definitions
    indicators  - Indicator codelist (CL_UNICEF_INDICATOR)
    
SYNTAX:
    unicefdata_xmltoyaml, type(string) xmlfile(string) outfile(string)
        [agency(string) version(string) contenttype(string) codelistid(string)
         codelistname(string) syncedat(string) source(string) append
         forcepython forcestata enrichdataflows fallbacksequencesout(string)]
    
OPTIONS:
    type(string)        - Database type (see SUPPORTED TYPES)
    xmlfile(string)     - Input XML file path
    outfile(string)     - Output YAML file path
    agency(string)      - Agency name (default: UNICEF)
    version(string)     - Metadata version (default: 2.0.0)
    contenttype(string) - Content type for watermark
    codelistid(string)  - Codelist ID for countries/regions
    codelistname(string)- Codelist name for countries/regions
    syncedat(string)    - Sync timestamp (auto-generated if not provided)
    source(string)      - Source URL for watermark
    append              - Append to existing file (no header)
    forcepython         - Force use of Python parser (requires Python 3.6+)
    forcestata          - Force use of pure Stata parser (no Python required)
    enrichdataflows     - For indicators: query API to add dataflows field
                          (requires Python + requests package, takes ~1-2 min)
    fallbacksequencesout(string) - Also generate fallback sequences YAML to
                          this path (only with enrichdataflows option)
    
RETURNS:
    r(count)    - Number of items parsed
    r(type)     - Database type processed
    r(parser)   - Parser used ("python" or "stata")
    r(python_rc) - Python's return code when the size switch chose it and
                  it failed (the Stata parser then wrote the file); 0 if
                  Python succeeded or was not tried
    
EXAMPLE:
    tempfile xml_data
    copy "https://sdmx.data.unicef.org/.../dataflow/UNICEF" "`xml_data'", public
    
    * Auto-detect best parser
    unicefdata_xmltoyaml, type(dataflows) xmlfile("`xml_data'") ///
        outfile("metadata/dataflows.yaml") agency(UNICEF)
    
    * Force Python parser
    unicefdata_xmltoyaml, type(dataflows) xmlfile("`xml_data'") ///
        outfile("metadata/dataflows.yaml") agency(UNICEF) forcepython
    
    * Force Stata parser (no Python required)
    unicefdata_xmltoyaml, type(dataflows) xmlfile("`xml_data'") ///
        outfile("metadata/dataflows_stataonly.yaml") agency(UNICEF) forcestata
    
    * Indicators with dataflow enrichment
    unicefdata_xmltoyaml, type(indicators) xmlfile("`xml_data'") ///
        outfile("metadata/indicators.yaml") agency(UNICEF) enrichdataflows
*/

*******************************************************************************
* Main entry point - wrapper with parser selection
*******************************************************************************

program define unicefdata_xmltoyaml, rclass
    version 14.0
    
    syntax, TYPE(string) XMLFILE(string) OUTFILE(string) ///
        [AGENCY(string) VERSION(string) CONTENTTYPE(string) ///
         CODELISTID(string) CODELISTNAME(string) SYNCEDAT(string) ///
         SOURCE(string) APPEND FORCEPYTHON FORCESTATA ENRICHDATAFLOWS ///
         FALLBACKSEQUENCESOUT(string)]
    
    * Set defaults
    if ("`agency'" == "") local agency "UNICEF"
    if ("`version'" == "") local version "2.0.0"
    if ("`contenttype'" == "") local contenttype "`type'"
    
    * Generate timestamp if not provided
    if ("`syncedat'" == "") {
        _unicef_utc_now
        local syncedat "`r(stamp)'"
    }
    
    * Validate type
    local valid_types "dataflows codelists countries regions dimensions attributes indicators"
    local type = lower("`type'")
    
    if (!strpos(" `valid_types' ", " `type' ")) {
        di as err "Invalid type: `type'"
        di as err "Valid types: `valid_types'"
        error 198
    }
    
    * Check that both force options are not specified
    if ("`forcepython'" != "" & "`forcestata'" != "") {
        di as err "Cannot specify both forcepython and forcestata options"
        error 198
    }
    
    * Determine which parser to use
    local use_python = 0
    local chunk_threshold = 500000  // 500KB - use Python for larger files
    
    if ("`forcepython'" != "") {
        local use_python = 1
    }
    else if ("`forcestata'" != "") {
        local use_python = 0
    }
    else {
        * Auto-detect based on file size
        quietly {
            capture checksum "`xmlfile'"
            if (_rc == 0 & !missing(r(filelen))) {
                if (r(filelen) > `chunk_threshold') {
                    local use_python = 1
                }
            }
        }
    }
    
    * Get schema configuration for this type
    _xmltoyaml_get_schema, type(`type')
    local xml_root     "`r(xml_root)'"
    local open_tag     "`r(open_tag)'"
    local close_tag    "`r(close_tag)'"
    local xml_filter   "`r(xml_filter)'"
    local id_attr      "`r(id_attr)'"
    local name_element "`r(name_element)'"
    local desc_element "`r(desc_element)'"
    local extra_attrs  "`r(extra_attrs)'"
    local yaml_fields  "`r(yaml_fields)'"
    local list_name    "`r(list_name)'"
    
    local parser_used = ""
    local count = 0
    local python_rc = 0
    
    if (`use_python') {
        * Use Python parser
        * Build enrichdataflows option for Python
        local enrich_opt ""
        if ("`enrichdataflows'" != "") {
            local enrich_opt "enrichdataflows"
        }
        
        * Build fallback sequences option for Python
        local fallback_opt ""
        if ("`fallbacksequencesout'" != "") {
            local fallback_opt `"fallbacksequencesout("`fallbacksequencesout'")"'
        }
        
        capture noisily unicefdata_xmltoyaml_py, ///
            type("`type'") ///
            xmlfile("`xmlfile'") ///
            outfile("`outfile'") ///
            agency("`agency'") ///
            version("`version'") ///
            source("`source'") ///
            codelistid("`codelistid'") ///
            codelistname("`codelistname'") ///
            `enrich_opt' `fallback_opt'
        
        local py_rc = _rc
        if (`py_rc' == 0) {
            local count = r(count)
            local parser_used "python"
        }
        else if ("`forcepython'" != "") {
            * Python was forced but failed
            di as err "Python parser failed with error `py_rc'"
            error `py_rc'
        }
        else {
            * The size switch chose Python and it failed. Say so, with its
            * return code: unicefdata_xmltoyaml_py has printed why above
            * (#225; this said "Python not available" whatever the cause).
            di as err "  Python XML parser failed (r(`py_rc')); the Stata parser writes `outfile' instead"
            local python_rc = `py_rc'
            local use_python = 0
        }
    }
    
    if (`use_python' == 0 & "`parser_used'" == "") {
        * Use native Stata parser
        _xmltoyaml_parse, ///
            xmlfile("`xmlfile'") ///
            outfile("`outfile'") ///
            type("`type'") ///
            xmlroot("`xml_root'") ///
            idattr("`id_attr'") ///
            opentag("`open_tag'") ///
            closetag("`close_tag'") ///
            nameelement("`name_element'") ///
            descelement("`desc_element'") ///
            extraattrs("`extra_attrs'") ///
            yamlfields("`yaml_fields'") ///
            listname("`list_name'") ///
            agency("`agency'") ///
            version("`version'") ///
            contenttype("`contenttype'") ///
            codelistid("`codelistid'") ///
            codelistname("`codelistname'") ///
            syncedat("`syncedat'") ///
            source("`source'") ///
            `append' forcestata
        
        local count = r(count)
        local parser_used "stata"
    }
    
    * Return results
    return scalar count = `count'
    return local type "`type'"
    return local parser "`parser_used'"
    return scalar python_rc = `python_rc'
end


*******************************************************************************
* _xmltoyaml_get_schema
* Was its own file, _/_xmltoyaml_get_schema.ado (v 1.1.0, 06Dec2025); a subprogram
* of this file since #455.
* Schema Registry - Returns XML structure definition for each type
* Now includes open_tag and close_tag for element detection
*******************************************************************************

program define _xmltoyaml_get_schema, rclass
    version 14.0
    
    syntax, TYPE(string)
    
    * Initialize defaults
    local xml_root ""
    local xml_filter ""
    local open_tag ""
    local close_tag ""
    local id_attr "id"
    local name_element "com:Name"
    local desc_element "com:Description"
    local extra_attrs ""
    local yaml_fields "id name"
    local list_name "items"
    
    *---------------------------------------------------------------------------
    * Schema definitions for each type
    *---------------------------------------------------------------------------
    
    if ("`type'" == "dataflows") {
        * SDMX Dataflow structure
        local xml_root "str:Dataflow"
        local open_tag "<str:Dataflow "
        local close_tag "</str:Dataflow>"
        local xml_filter "*<str:Dataflow *id=*"
        local id_attr "id"
        local name_element "com:Name"
        local desc_element ""
        local extra_attrs "version agencyID"
        local yaml_fields "id name version agency_id"
        local list_name "dataflows"
    }
    
    else if ("`type'" == "codelists") {
        * Generic codelist items
        local xml_root "str:Code"
        local open_tag "<str:Code "
        local close_tag "</str:Code>"
        local xml_filter "*<str:Code *id=*"
        local id_attr "id"
        local name_element "com:Name"
        local desc_element "com:Description"
        local extra_attrs ""
        local yaml_fields "id name description"
        local list_name "codes"
    }
    
    else if ("`type'" == "countries") {
        * Country codes (CL_COUNTRY)
        local xml_root "str:Code"
        local open_tag "<str:Code "
        local close_tag "</str:Code>"
        local xml_filter "*<str:Code *id=*"
        local id_attr "id"
        local name_element "com:Name"
        local desc_element ""
        local extra_attrs ""
        local yaml_fields "id name"
        local list_name "countries"
    }
    
    else if ("`type'" == "regions") {
        * Regional codes (CL_WORLD_REGIONS)
        local xml_root "str:Code"
        local open_tag "<str:Code "
        local close_tag "</str:Code>"
        local xml_filter "*<str:Code *id=*"
        local id_attr "id"
        local name_element "com:Name"
        local desc_element ""
        local extra_attrs ""
        local yaml_fields "id name"
        local list_name "regions"
    }
    
    else if ("`type'" == "dimensions") {
        * DSD Dimension definitions
        local xml_root "str:Dimension"
        local open_tag "<str:Dimension "
        local close_tag "</str:Dimension>"
        local xml_filter "*<str:Dimension *id=*"
        local id_attr "id"
        local name_element ""
        local desc_element ""
        local extra_attrs "position"
        local yaml_fields "id position codelist"
        local list_name "dimensions"
    }
    
    else if ("`type'" == "attributes") {
        * DSD Attribute definitions
        local xml_root "str:Attribute"
        local open_tag "<str:Attribute "
        local close_tag "</str:Attribute>"
        local xml_filter "*<str:Attribute *id=*"
        local id_attr "id"
        local name_element ""
        local desc_element ""
        local extra_attrs ""
        local yaml_fields "id codelist"
        local list_name "attributes"
    }
    
    else if ("`type'" == "indicators") {
        * Indicator codelist (CL_UNICEF_INDICATOR)
        local xml_root "str:Code"
        local open_tag "<str:Code "
        local close_tag "</str:Code>"
        local xml_filter "*<str:Code *id=*"
        local id_attr "id"
        local name_element "com:Name"
        local desc_element "com:Description"
        local extra_attrs ""
        local yaml_fields "code name description category"
        local list_name "indicators"
    }
    
    * Return schema
    return local xml_root "`xml_root'"
    return local open_tag "`open_tag'"
    return local close_tag "`close_tag'"
    return local xml_filter "`xml_filter'"
    return local id_attr "`id_attr'"
    return local name_element "`name_element'"
    return local desc_element "`desc_element'"
    return local extra_attrs "`extra_attrs'"
    return local yaml_fields "`yaml_fields'"
    return local list_name "`list_name'"
end


*******************************************************************************
* _xmltoyaml_parse
* Was its own file, _/_xmltoyaml_parse.ado (v 1.1.0, 06Dec2025); a subprogram
* of this file since #455.
* XML Parser - Processes XML file according to schema
* Prefers Python for robust processing, falls back to Stata for compatibility
* Now receives open_tag and close_tag from schema
*******************************************************************************

program define _xmltoyaml_parse, rclass
    version 14.0
    
    syntax, XMLFILE(string) OUTFILE(string) TYPE(string) ///
        XMLROOT(string) IDATTR(string) ///
        OPENTAG(string) CLOSETAG(string) ///
        [NAMEELEMENT(string) DESCELEMENT(string) EXTRAATTRS(string) ///
         YAMLFIELDS(string) LISTNAME(string) AGENCY(string) ///
         VERSION(string) CONTENTTYPE(string) CODELISTID(string) ///
         CODELISTNAME(string) SYNCEDAT(string) SOURCE(string) APPEND ///
         FORCESTATA]
    
    capture confirm file "`xmlfile'"
    if (_rc != 0) {
        di as err "XML file not found: `xmlfile'"
        return scalar count = 0
        exit
    }
    
    * Try Python first (preferred method) unless forcestata is specified
    if ("`forcestata'" == "") {
        capture noisily _xmltoyaml_parse_python, ///
            xmlfile("`xmlfile'") ///
            outfile("`outfile'") ///
            type("`type'") ///
            agency("`agency'") ///
            version("`version'") ///
            contenttype("`contenttype'") ///
            codelistid("`codelistid'") ///
            codelistname("`codelistname'") ///
            syncedat("`syncedat'") ///
            source("`source'") ///
            `append'
        
        local py_rc = _rc
        local py_count = r(count)
        
        if (`py_rc' == 0 & `py_count' > 0) {
            return scalar count = `py_count'
            exit
        }
        * Python failed or not available, fall back to Stata
        di as txt "  Python not available or failed, using Stata parser..."
    }
    
    * Stata processing (fallback for older Stata versions without Python)
    _xmltoyaml_parse_stata, ///
        xmlfile("`xmlfile'") ///
        outfile("`outfile'") ///
        type("`type'") ///
        xmlroot("`xmlroot'") ///
        idattr("`idattr'") ///
        opentag("`opentag'") ///
        closetag("`closetag'") ///
        nameelement("`nameelement'") ///
        descelement("`descelement'") ///
        extraattrs("`extraattrs'") ///
        listname("`listname'") ///
        agency("`agency'") ///
        version("`version'") ///
        contenttype("`contenttype'") ///
        codelistid("`codelistid'") ///
        codelistname("`codelistname'") ///
        syncedat("`syncedat'") ///
        source("`source'") ///
        `append'
    
    return scalar count = r(count)
end


*******************************************************************************
* _xmltoyaml_parse_python
* Was its own file, _/_xmltoyaml_parse_python.ado (v 1.2.0, 06Dec2025); a subprogram
* of this file since #455.
* Python-based XML parser - Uses shell Python for robust cross-platform processing
*******************************************************************************

program define _xmltoyaml_parse_python, rclass
    version 14.0
    
    syntax, XMLFILE(string) OUTFILE(string) TYPE(string) ///
        [AGENCY(string) VERSION(string) CONTENTTYPE(string) ///
         CODELISTID(string) CODELISTNAME(string) SYNCEDAT(string) ///
         SOURCE(string) APPEND]
    
    * Find Python helper script - multiple strategies
    local python_script ""
    
    * Strategy 1: findfile in adopath
    capture findfile unicefdata_xml2yaml.py
    if (_rc == 0) {
        local python_script "`r(fn)'"
    }
    
    * Strategy 2: Find relative to unicefdata_xmltoyaml.ado location (look in py/ sibling)
    if ("`python_script'" == "") {
        capture findfile unicefdata_xmltoyaml.ado
        if (_rc == 0) {
            local ado_path "`r(fn)'"
            * Get directory: remove filename to get directory
            local ado_dir = substr("`ado_path'", 1, strlen("`ado_path'") - strlen("unicefdata_xmltoyaml.ado"))
            * Look in sibling py/ folder
            local trypath "`ado_dir'../py/unicefdata_xml2yaml.py"
            capture confirm file "`trypath'"
            if (_rc == 0) {
                local python_script "`trypath'"
            }
        }
    }
    
    * Strategy 3: Hardcoded development path (fallback)
    if ("`python_script'" == "") {
        local dev_paths `""D:/jazevedo/GitHub/unicefData/stata/src/py/unicefdata_xml2yaml.py" "D:\jazevedo\GitHub\unicefData\stata\src\py\unicefdata_xml2yaml.py""'
        foreach path in `dev_paths' {
            capture confirm file `path'
            if (_rc == 0) {
                local python_script `path'
                continue, break
            }
        }
    }
    
    * Strategy 4: Search in common locations relative to pwd
    if ("`python_script'" == "") {
        local rel_paths `""stata/src/py/unicefdata_xml2yaml.py" "src/py/unicefdata_xml2yaml.py" "py/unicefdata_xml2yaml.py" "unicefdata_xml2yaml.py""'
        foreach path in `rel_paths' {
            capture confirm file "`path'"
            if (_rc == 0) {
                local python_script "`path'"
                continue, break
            }
        }
    }
    
    if ("`python_script'" == "") {
        di as txt "  Python XML helper script not found"
        di as txt "  Searched: findfile, relative to ado, dev paths, pwd"
        return scalar count = 0
        exit
    }
    
    di as txt "  Found Python script: `python_script'"
    di as txt "  Using Python for XML processing..."
    
    * Build Python command - use forward slashes for cross-platform compatibility
    local python_script = subinstr("`python_script'", "\", "/", .)
    local xmlfile_clean = subinstr("`xmlfile'", "\", "/", .)
    local outfile_clean = subinstr("`outfile'", "\", "/", .)
    
    * Build command arguments separately to avoid quoting issues
    local dq = char(34)
    local args `type' `dq'`xmlfile_clean'`dq' `dq'`outfile_clean'`dq'
    
    if ("`version'" != "") {
        local args `args' --version `dq'`version'`dq'
    }
    if ("`agency'" != "") {
        local args `args' --agency `dq'`agency'`dq'
    }
    if ("`source'" != "") {
        local args `args' --source `dq'`source'`dq'
    }
    if ("`codelistid'" != "") {
        local args `args' --codelist-id `dq'`codelistid'`dq'
    }
    if ("`codelistname'" != "") {
        local args `args' --codelist-name `dq'`codelistname'`dq'
    }
    
    * Run Python script via shell - use char(34) quotes to protect paths
    capture noisily shell python `dq'`python_script'`dq' `args'
    local shell_rc = _rc
    
    if (`shell_rc' != 0) {
        di as txt "  Shell command returned error code: `shell_rc'"
    }
    
    * Check if output was created
    capture confirm file "`outfile'"
    if (_rc != 0) {
        di as txt "  Python XML processing did not create output file"
        return scalar count = 0
        exit
    }
    
    * Count items in output
    tempname fh
    local count = 0
    file open `fh' using "`outfile'", read text
    file read `fh' line
    while (!r(eof)) {
        * Count entries - look for "  - id:" or "  CODE:" patterns
        if (strpos("`line'", "  - id:") > 0) {
            local count = `count' + 1
        }
        else if (regexm("`line'", "^  [A-Z][A-Z0-9_-]+:$")) {
            local count = `count' + 1
        }
        file read `fh' line
    }
    file close `fh'
    
    if (`count' > 0) {
        di as txt "  Parsed `count' items using Python"
    }
    return scalar count = `count'
end


*******************************************************************************
* _xmltoyaml_parse_stata
* Was its own file, _/_xmltoyaml_parse_stata.ado (v 1.2.0, 10Dec2026); a subprogram
* of this file since #455.
* Standard Stata-based XML parser for smaller files
* v1.2.0: _xmltoyaml_parse_lines writes the whole file, header included,
*         every value quoted by one helper (#225); no filefilter pass
* Now receives open_tag and close_tag from schema
*******************************************************************************

program define _xmltoyaml_parse_stata, rclass
    version 14.0
    
    syntax, XMLFILE(string) OUTFILE(string) TYPE(string) ///
        XMLROOT(string) IDATTR(string) ///
        OPENTAG(string) CLOSETAG(string) ///
        [NAMEELEMENT(string) DESCELEMENT(string) EXTRAATTRS(string) ///
         YAMLFIELDS(string) LISTNAME(string) AGENCY(string) ///
         VERSION(string) CONTENTTYPE(string) CODELISTID(string) ///
         CODELISTNAME(string) SYNCEDAT(string) SOURCE(string) APPEND]
    
    * _xmltoyaml_parse_lines reads the XML and writes the file (header and
    * items) in Mata. It used to get a file handle with the header already
    * written here, through Stata macros, unquoted (#225).
    _xmltoyaml_parse_lines, ///
        outfile("`outfile'") ///
        inputfile("`xmlfile'") ///
        type("`type'") ///
        idattr("`idattr'") ///
        opentag("`opentag'") ///
        closetag("`closetag'") ///
        nameelement("`nameelement'") ///
        descelement("`descelement'") ///
        extraattrs("`extraattrs'") ///
        listname("`listname'") ///
        agency("`agency'") ///
        version("`version'") ///
        contenttype("`contenttype'") ///
        codelistid("`codelistid'") ///
        codelistname("`codelistname'") ///
        syncedat("`syncedat'") ///
        source("`source'") ///
        `append'
    local count = r(count)

    return scalar count = `count'
end
