# Minimal FreeType 2 bindings used by Crune's runtime font engine.
#
# We deliberately bind only public struct prefixes and functions needed to load
# faces, read size metrics, rasterize glyphs, and query kerning. FreeType owns
# all memory behind the handles; Crune only reads the documented public fields.
@[Link("freetype")]
lib LibFreeType
  alias FT_Long = LibC::Long
  alias FT_Fixed = LibC::Long
  alias FT_Pos = LibC::Long
  alias FT_Int = Int32
  alias FT_UInt = UInt32
  alias FT_Short = Int16
  alias FT_UShort = UInt16
  alias FT_String = LibC::Char

  # C enums are all represented as 32-bit values here.
  FT_LOAD_DEFAULT      = 0
  FT_LOAD_RENDER       = 1 << 2
  FT_LOAD_TARGET_LIGHT = 1 << 16

  FT_PIXEL_MODE_MONO = 1
  FT_PIXEL_MODE_GRAY = 2

  FT_KERNING_DEFAULT  = 0_u32
  FT_KERNING_UNFITTED = 1_u32

  # Opaque handles.
  alias FT_Library = Void*
  alias FT_Face = Pointer(FT_FaceRec)
  alias FT_Size = Pointer(FT_SizeRec)
  alias FT_GlyphSlot = Pointer(FT_GlyphSlotRec)
  alias FT_CharMap = Void*

  struct FT_Generic
    data : Void*
    finalizer : Void*
  end

  struct FT_BBox
    x_min : FT_Pos
    y_min : FT_Pos
    x_max : FT_Pos
    y_max : FT_Pos
  end

  struct FT_Vector
    x : FT_Pos
    y : FT_Pos
  end

  # Only the public bitmap fields needed for grayscale/mono rasterization.
  struct FT_Bitmap
    rows : UInt32
    width : UInt32
    pitch : FT_Int
    buffer : UInt8*
    num_grays : FT_UShort
    pixel_mode : UInt8
    palette_mode : UInt8
    palette : Void*
  end

  struct FT_Glyph_Metrics
    width : FT_Pos
    height : FT_Pos
    hori_bearing_x : FT_Pos
    hori_bearing_y : FT_Pos
    hori_advance : FT_Pos
    vert_bearing_x : FT_Pos
    vert_bearing_y : FT_Pos
    vert_advance : FT_Pos
  end

  struct FT_Size_Metrics
    x_ppem : FT_UShort
    y_ppem : FT_UShort
    x_scale : FT_Fixed
    y_scale : FT_Fixed
    ascender : FT_Pos
    descender : FT_Pos
    height : FT_Pos
    max_advance : FT_Pos
  end

  struct FT_SizeRec
    face : FT_Face
    generic : FT_Generic
    metrics : FT_Size_Metrics
  end

  # Public prefix through bitmap_top. The omitted trailing private fields do not
  # affect the offsets of the fields read here.
  struct FT_GlyphSlotRec
    library : FT_Library
    face : FT_Face
    next : FT_GlyphSlot
    glyph_index : FT_UInt
    generic : FT_Generic
    metrics : FT_Glyph_Metrics
    linear_hori_advance : FT_Fixed
    linear_vert_advance : FT_Fixed
    advance : FT_Vector
    format : UInt32
    bitmap : FT_Bitmap
    bitmap_left : FT_Int
    bitmap_top : FT_Int
  end

  # Public prefix through `charmap`.
  struct FT_FaceRec
    num_faces : FT_Long
    face_index : FT_Long
    face_flags : FT_Long
    style_flags : FT_Long
    num_glyphs : FT_Long
    family_name : FT_String*
    style_name : FT_String*
    num_fixed_sizes : FT_Int
    available_sizes : Void*
    num_charmaps : FT_Int
    charmaps : FT_CharMap*
    generic : FT_Generic
    bbox : FT_BBox
    units_per_em : FT_UShort
    ascender : FT_Short
    descender : FT_Short
    height : FT_Short
    max_advance_width : FT_Short
    max_advance_height : FT_Short
    underline_position : FT_Short
    underline_thickness : FT_Short
    glyph : FT_GlyphSlot
    size : FT_Size
    charmap : FT_CharMap
  end

  fun init_free_type = FT_Init_FreeType(library : FT_Library*) : Int32
  fun done_free_type = FT_Done_FreeType(library : FT_Library) : Int32
  fun new_face = FT_New_Face(library : FT_Library, filepathname : FT_String*, face_index : FT_Long, aface : FT_Face*) : Int32
  fun done_face = FT_Done_Face(face : FT_Face) : Int32
  fun set_pixel_sizes = FT_Set_Pixel_Sizes(face : FT_Face, pixel_width : FT_UInt, pixel_height : FT_UInt) : Int32
  fun load_char = FT_Load_Char(face : FT_Face, char_code : LibC::ULong, load_flags : Int32) : Int32
  fun load_glyph = FT_Load_Glyph(face : FT_Face, glyph_index : FT_UInt, load_flags : Int32) : Int32
  fun get_char_index = FT_Get_Char_Index(face : FT_Face, charcode : LibC::ULong) : FT_UInt
  fun get_kerning = FT_Get_Kerning(face : FT_Face, left_glyph : FT_UInt, right_glyph : FT_UInt, kern_mode : FT_UInt, akerning : FT_Vector*) : Int32
end
