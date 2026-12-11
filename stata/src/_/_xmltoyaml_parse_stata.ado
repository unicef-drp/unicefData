*******************************************************************************
* _xmltoyaml_parse_stata
*! v 1.2.0   10Dec2026               by Joao Pedro Azevedo (UNICEF)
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
