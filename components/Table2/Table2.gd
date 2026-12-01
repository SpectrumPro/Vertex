# Copyright (c) 2026 Liam Sherwin. All rights reserved.
# This file is part of the Spectrum Lighting Controller, licensed under the GPL v3.0 or later.
# See the LICENSE file for details.

class_name Table2 extends UIComponent
## Renders a Table with Rows, Columns, and Cells


## Emitted when the current selection is changed
signal selection_changed()

## Emitted when an edit is requested on cells that do not contain a SettingsModule
signal edit_requested(cells: Array[Cell])


## Default Column width
const COLUMN_WIDTH: int = 100

## Min width in pixels for columns
const COLUMN_MIN_WIDTH: int = 20

## Min width in pixels for columns auto title width
const COLUMN_MIN_AUTO_WIDTH: int = COLUMN_WIDTH

## Default row height
const ROW_HEIGHT: int = 40

## Height for the column headderr
const COLUMN_HEADDER_HEIGHT: int = 40

## Width for the row headder
const ROW_HEADDER_WIDTH: int = 40

## Margin in px
const MARGIN: int = 5

## Cell hover bg color
const CELL_HOVER_COLOR: Color = Color(0.458, 0.458, 0.458, 0.353)

## Row hilight color
const ROW_HILIGHT_COLOR: Color = Color("0f7af53a")

## Cell select color
const CELL_SELECT_COLOR: Color = Color("0f7af5c2")

## Amount to lighten the text of cells when they are selected
const CELL_TEXT_SELECTED_LIGHTEN: float = 1

## Font color
const FONT_COLOR: Color = Color(0.869, 0.869, 0.869, 1.0)

## Scroll step in pixels
const SCROLL_STEP: Vector2 = Vector2(20, 10)

## Width in px for column borders when they are pinned
const PINNED_BORDER_WIDTH: int = 4


## Enum for SortDirection
enum SortDirection {
	ASCENDING,		## Sort A-Z
	DESCENDING		## Sort Z-A
}


## The HScrollBar
@onready var _h_scroll_bar: HScrollBar = %HScrollBar

## The VScrollBar
@onready var _v_scroll_bar: VScrollBar = %VScrollBar

## The CanvasItem to draw on
@onready var _canvas: Control = %Canvas

## The SelectBox
@onready var _select_box: SelectBox = %SelectBox


## Stores all rows
var _rows: Array[Row]

## Stores all column
var _columns: Array[Column]

## Current cached size of the table
var _size_cache: Vector2 = Vector2.ZERO

## Set for storing current selection
var _selection: Set = Set.new(TYPE_OBJECT)

## The TableItem currently being hovered
var _curent_hovered_item: TableItem

## Current SortDirection
var _sort_direction: SortDirection = SortDirection.ASCENDING

## The Column used to sort the table by
var _sort_column: Column

## The font used in all text
var _font: Font

## Font size in pixels
var _font_size: int

## Margin to add when rendering font from bottom left cornor 
var _text_margin: Vector2 = Vector2(5, -1)

## The column up to which is pinned
var _pinned_column: Column

## The StyleBox used for headder bars
var _headder_bar_theme: StyleBox = preload("uid://b0mo3v7qocc4r")

## The StyleBox used for the table background
var _table_backgroud_theme: StyleBox = preload("uid://ivg5xu85gbgt")

## Set to store the queue of canvas items that need to be cleared
var _canvas_clear_queue: Set = Set.new(TYPE_RID)

## Stores the current column being resized when holding alt key
## Saved here to avoid jumping columns when moving mouse fast
var _active_mouse_resize_column: Column


## init
func _init(p_uuid: String = UUID.v4(), ...p_args: Array[Variant]) -> void:
	super._init(p_uuid, p_args)
	_set_class_name("Table2")


## ready
func _ready() -> void:
	_font = ThemeDB.fallback_font
	_font_size = ThemeDB.fallback_font_size
	
	_canvas.resized.connect(_on_canvas_resized)
	_canvas.gui_input.connect(_on_canvas_gui_input)
	_canvas.mouse_exited.connect(_on_canvas_mouse_exited)
	_canvas.draw.connect(_draw_table)
	
	_recompute_all()


## draw
func _draw_table() -> void:
	var scroll: Vector2 = _get_scroll_offset()
	
	for item: RID in _canvas_clear_queue.get_as_array():
		RenderingServer.canvas_item_clear(item)
	
	_canvas_clear_queue.clear()
	
	_canvas.draw_style_box(_headder_bar_theme, get_header_index_rect())
	_canvas.draw_style_box(_headder_bar_theme, get_row_headers_rect())
	_canvas.draw_style_box(_headder_bar_theme, get_column_headers_rect())
	_canvas.draw_style_box(_table_backgroud_theme, get_table_rect())
	
	for row: Row in _rows:
		row._draw(_canvas, scroll)
	
	for column: Column in _columns:
		if not column.is_visable():
			continue
		
		column._draw(_canvas, scroll)


## Creates and returns a new Row 
func create_row() -> Row:
	var new_row: Row = Row.new(self, _rows.size(), ROW_HEIGHT, _size_cache.y)
	
	_size_cache.y += new_row.get_height()
	queue_redraw_table()
	queue(_update_scroll_bars)
	
	_rows.append(new_row)
	return new_row


## Creates and return a new Column
func create_column() -> Column:
	var new_column: Column = Column.new(self, _columns.size(), COLUMN_WIDTH, _size_cache.x)
	
	_size_cache.x += new_column.get_width()
	queue_redraw_table()
	queue(_update_scroll_bars)
	
	_columns.append(new_column)
	return new_column


## Removes the given row, frees from memory
func remove_row(p_row: Row) -> void:
	if p_row.get_table() != self:
		return
	
	_rows.erase(p_row)
	p_row._delete()
	p_row.free()
	
	queue(_recompute_rows)
	queue(_update_scroll_bars)
	queue_redraw_table()


## Removes the given column, frees from memory
func remove_column(p_column: Column) -> void:
	if p_column.get_table() != self:
		return
	
	if _sort_column == p_column:
		set_sort_column(null)
	
	_columns.erase(p_column)
	p_column._delete()
	p_column.free()
	
	queue(_recompute_columns)
	queue(_update_scroll_bars)
	queue_redraw_table()


## Clears all rows and columns in the table
func clear() -> void:
	clear_data()
	
	for column: Column in _columns.duplicate():
		remove_column(column)
	
	_recompute_columns()


## Clears all rows, keeping columns
func clear_data() -> void:
	for row: Row in _rows.duplicate():
		remove_row(row)
	
	_recompute_rows()


## Sorts the rows in the table based on cells in the given column
func sort_table(p_column: Column = _sort_column, p_direction: SortDirection = _sort_direction) -> void:
	if not is_instance_valid(_sort_column) or _sort_column.get_table() != self:
		return
	
	var row_values: Array[Array]
	
	for row: Row in _rows:
		row_values.append([
			row,
			row.get_cell_at_column(_sort_column).get_value()
		])
	
	row_values.sort_custom(func(a: Array, b: Array): 
		var a_value: Variant = a[1]
		var b_value: Variant = b[1]
		
		match _sort_direction:
			SortDirection.ASCENDING:
				return a_value.naturalnocasecmp_to(b_value) < 0
			SortDirection.DESCENDING:
				return a_value.naturalnocasecmp_to(b_value) > 0
	)
	
	for index: int in range(row_values.size()):
		row_values[index][0].set_index(index)


## Deselects all cells in the table
func deselect_all() -> void:
	if not _selection.size():
		return
	
	for cell: Cell in _selection.get_as_array():
		cell._set_selected(false)
	
	_selection.clear()
	
	queue(_emit_selection)
	queue_redraw_table()


## Edits the selected cells, in the selection order
func edit_selected() -> void:
	if not _selection.size():
		return
	
	var selection: Array = _selection.get_as_array()
	var first: Cell = selection[0]
	var is_settings_module: bool = first.is_using_settings_module()
	
	filter_selection(
		null, 
		first.get_settings_module().get_data_type() if is_settings_module else Data.Type.NULL
	)
	
	if is_settings_module:
		Popups.USettingsModule(self, _selection.get_as_array().map(func (p_cell: Cell):
			return p_cell.get_settings_module()
		))
	else:
		var cells: Array[Cell]
		
		cells.assign(_selection.get_as_array())
		edit_requested.emit(cells)


## Updates and filters the selection to match the given inputs.
## p_data_type is used to filter SettingsModules. 
func filter_selection(p_column: Column, p_data_type: Data.Type = Data.Type.NULL) -> void:
	for cell: Cell in _selection.get_as_array():
		if is_instance_valid(p_column) and p_column != cell.get_column():
			cell.set_selected(false)
		
		if p_data_type not in [Data.Type.NULL, Data.Type.ANY] \
		and cell.is_using_settings_module() \
		and cell.get_settings_module().get_data_type() != p_data_type:
			cell.set_selected(false)


## Queues a table sort with the current sort settings
func queue_sort() -> void:
	queue(sort_table)


## Queues a redraw of the table
func queue_redraw_table() -> void:
	queue(_canvas.queue_redraw)


## Sets the index of the given row
func set_row_index(p_row: Row, p_new_index: int) -> void:
	if p_row.get_table() != self:
		return
	
	var old_index: int = p_row.get_index()
	
	if (
		old_index == p_new_index
		or p_new_index < 0 or p_new_index >= _rows.size()
		or old_index < 0 or old_index >= _rows.size()
	):
		return
	
	_rows.remove_at(old_index)
	_rows.insert(p_new_index, p_row)
	
	_recompute_rows()
	queue_redraw_table()


## Sets the height in pixels of the given row
func set_row_height(p_row: Row, p_height: int) -> void:
	if p_row.get_table() != self:
		return
	
	if p_height < 0:
		return
	
	p_row._set_height(p_height)
	
	_recompute_rows()
	queue_redraw_table()


## Sets the index of the given Column
func set_column_index(p_column: Column, p_index: int) -> void:
	if p_column.get_table() != self:
		return
	
	if p_column.get_index() == p_index or p_index < 0 or p_index >= _columns.size():
		return
	
	_columns.remove_at(p_column.get_index())
	_columns.insert(p_index, p_column)
	
	_recompute_columns()
	queue_redraw_table()


## Sets the width in pixels of the given column
func set_column_width(p_column: Column, p_width: int) -> void:
	if p_column.get_table() != self:
		return
	
	if p_width < 0:
		return
	
	p_column._set_width(p_width)
	
	_recompute_columns()
	queue_redraw_table()


## Sets a columns visable state
func set_column_visable(p_column: Column, p_visable: bool) -> void:
	if p_column.get_table() != self:
		return
	
	p_column._set_visable(p_visable)
	
	_recompute_columns()
	queue_redraw_table()


## Sets the selected state of the given cell
func set_cell_selected(p_cell: Cell, p_selected: bool) -> void:
	if p_cell.get_table() != self:
		return
	
	p_cell._set_selected(p_selected)
	_selection.remove(p_cell)
	
	if p_selected:
		_selection.add(p_cell)
	
	queue(_emit_selection)
	queue_redraw_table()


## Sets the column to sort the table by
func set_sort_column(p_column: Column) -> void:
	if not is_instance_valid(p_column):
		_sort_column = null
		return
	
	if p_column.get_table() != self:
		return
	
	_sort_column = p_column
	queue_sort()


## Sets the direction to sort the table by
func set_sort_direction(p_direction: SortDirection) -> void:
	_sort_direction = p_direction
	queue_sort()


## Sets the scroll on the table
func set_scroll(p_scroll: Vector2) -> void:
	_h_scroll_bar.set_value(p_scroll.x)
	_v_scroll_bar.set_value(p_scroll.y)


## Sets the column to pinn, all colums before it will also be pinned
func set_pinned_column(p_column: Column) -> void:
	if is_instance_valid(p_column) and p_column.get_table() != self:
		return
	
	_pinned_column = p_column
	queue_redraw_table()


## Returns the row at the given index, or null
func get_row(p_index: int) -> Row:
	if p_index < 0 or p_index >= _rows.size():
		return null
	
	return _rows[p_index]


## Returns the column at the given index or null
func get_column(p_index: int) -> Column:
	if p_index < 0 or p_index >= _columns.size():
		return null
	
	return _columns[p_index]


## Returns all Rows in this Table
func get_rows() -> Array[Row]:
	return _rows.duplicate()


## Returns all columns in this Table
func get_columns() -> Array[Column]:
	return _columns.duplicate()


## Returns the number of rows
func get_num_rows() -> int:
	return _rows.size()


## Returns the number of columns
func get_num_columns() -> int:
	return _columns.size()


## Returns all selected Cells in selection order
func get_selected() -> Array[Cell]:
	var selected: Array[Cell]
	
	selected.assign(_selection.get_as_array())
	return selected


## Returns all selected rows
func get_selected_rows() -> Array[Row]:
	var selected: Set = Set.new(TYPE_OBJECT)
	var result: Array[Row]
	
	for cell: Cell in _selection.get_as_array():
		selected.add(cell.get_row())
	
	result.assign(selected.get_as_array())
	return result


## Returns the first selected item
func get_first_selected() -> Cell:
	var selected: Array = _selection.get_as_array()
	
	if selected.size():
		return selected[0]
	else:
		return null


## Returns the last selected item
func get_last_selected() -> Cell:
	var selected: Array = _selection.get_as_array()
	
	if selected.size():
		return selected[-1]
	else:
		return null


## Returns the size of the selection
func get_selection_size() -> int:
	return _selection.size()


## Returns the sort column
func get_sort_column() -> Column:
	return _sort_column


## Returns the sort direction
func get_sort_direction() -> SortDirection:
	return _sort_direction


## Gets the current scroll position
func get_scroll() -> Vector2:
	return Vector2(
		_h_scroll_bar.get_value(),
		_v_scroll_bar.get_value()
	)


## Gets the pinned column
func get_pinned_column() -> Column:
	return _pinned_column


## Returns the position on screeen where pinning ends
func get_pinned_position() -> int:
	if not _pinned_column:
		return 0
	
	return _pinned_column.get_rect().end.x


## Returns the font used by this table
func get_font() -> Font:
	return _font


## Returns the font sized used by this table
func get_font_size() -> int:
	return _font_size


## Returns the font margin
func get_font_margin() -> Vector2:
	return _text_margin


## Returns the size in pixels of the drawn table, not the node size
func get_table_size() -> Vector2:
	return _size_cache


## Returns the Vector2 where drawing the table main content starts
func get_table_draw_start() -> Vector2:
	return Vector2(
		ROW_HEADDER_WIDTH + MARGIN,
		COLUMN_HEADDER_HEIGHT + MARGIN
	).abs()


## Returns the Rect2 for the table's main content
func get_table_rect() -> Rect2:
	return Rect2(
		get_table_draw_start(),
		_canvas.size - get_table_draw_start()
	).abs()


## Returns the Rect2 for the index between row and colum headers
func get_header_index_rect() -> Rect2:
	return Rect2(
		Vector2.ZERO,
		Vector2(
			ROW_HEADDER_WIDTH,
			COLUMN_HEADDER_HEIGHT
		)
	).abs()


## Returns the Rect2 for the row headers
func get_row_headers_rect() -> Rect2:
	return Rect2(
		Vector2(
			0,
			COLUMN_HEADDER_HEIGHT + MARGIN
		),
		Vector2(
			ROW_HEADDER_WIDTH,
			_canvas.size.y - (COLUMN_HEADDER_HEIGHT + MARGIN)
		)
	).abs()


## Returns the Rect2 for the column headers
func get_column_headers_rect() -> Rect2:
	return Rect2(
		Vector2(
			ROW_HEADDER_WIDTH + MARGIN,
			0
		),
		Vector2(
			_canvas.size.x - (ROW_HEADDER_WIDTH + MARGIN),
			COLUMN_HEADDER_HEIGHT,
		)
	).abs()


## Returns the TableItem at the given position
func get_item_at_position(p_position: Vector2) -> TableItem:
	if get_table_rect().has_point(p_position):
		return get_cell_at_position(p_position)
	
	elif get_row_headers_rect().has_point(p_position):
		return get_row_at_position(p_position)
	
	elif get_column_headers_rect().has_point(p_position):
		return get_column_at_position(p_position)
	
	else:
		return null


## Returns the Cell at the given position, or null
func get_cell_at_position(p_position: Vector2) -> Cell:
	for row: Row in _rows:
		for cell: Cell in row.get_cells().values():
			if cell.get_rect(_get_scroll_offset()).has_point(p_position) and cell.is_visable():
				return cell
	
	return null


## Returns the row at the given position, or null
func get_row_at_position(p_position: Vector2) -> Row:
	for row: Row in _rows:
		if row.get_full_rect(_get_scroll_offset()).has_point(p_position) and row.is_visable():
			return row
	
	return null


## Returns the column at the given position, or null
func get_column_at_position(p_position: Vector2) -> Column:
	for column: Column in _columns:
		if column.get_full_rect(_get_scroll_offset()).has_point(p_position) and column.is_visable():
			return column
	
	return null


## Returns true if any cells are selected
func is_any_selected() -> bool:
	return bool(_selection.size())


## Returns true if this Table has any rows
func has_rows() -> bool:
	return bool(_rows.size())


## Returns true if this Table has any column
func has_columns() -> bool:
	return bool(_columns.size())


## Emits the selection changed signal, should be called with queue()
func _emit_selection() -> void:
	selection_changed.emit()


## Recomputes dimenctions for the whole table
func _recompute_all() -> void:
	_recompute_rows()
	_recompute_columns()
	

## Recomputes row indexes and table height
func _recompute_rows() -> void:
	_size_cache.y = get_table_draw_start().y + MARGIN
	
	for row_index: int in range(_rows.size()):
		var row: Row = _rows[row_index]
		
		row._set_index(row_index)
		row._set_position(_size_cache.y)
		
		_size_cache.y += row.get_height()


## Recomputes row indexes and table height
func _recompute_columns() -> void:
	_size_cache.x = get_table_draw_start().x + MARGIN
	
	for column_index: int in range(_columns.size()):
		var column: Column = _columns[column_index]
		
		column._set_index(column_index)
		column._set_position(_size_cache.x)
		
		if column.is_visable():
			_size_cache.x += column.get_width()


## Updates the visability and value of scroll bars
func _update_scroll_bars() -> void:
	_h_scroll_bar.set_visible(_size_cache.x > _canvas.size.x)
	_v_scroll_bar.set_visible(_size_cache.y > _canvas.size.y)
	
	_h_scroll_bar.max_value = _size_cache.x
	_v_scroll_bar.max_value = _size_cache.y
	
	_h_scroll_bar.page = _canvas.size.x
	_v_scroll_bar.page = _canvas.size.y


## Returns the draw offset, based on scroll
func _get_scroll_offset() -> Vector2:
	return Vector2(
		-_h_scroll_bar.value,
		-_v_scroll_bar.value
	)


## Selects the cell at the given position
func _select_item_at_position(p_position: Vector2) -> void:
	var item: TableItem = get_item_at_position(p_position)
	var control_pressed: bool = Input.is_key_pressed(KEY_CTRL)
	
	if not is_instance_valid(item):
		if not control_pressed:
			deselect_all()
		
		return
	
	var is_selected: bool = item.is_seleced()
	var shift_pressed: bool = Input.is_key_pressed(KEY_SHIFT)
	
	if not control_pressed:
		deselect_all()
	
	item.set_selected(not is_selected if control_pressed else true, shift_pressed)
	queue_redraw_table()


## Sets the current hovered TableItem to the item under the given position
func _hover_item_at_position(p_position: Vector2) -> void:
	var hovered_item: TableItem = get_item_at_position(p_position)
	
	if hovered_item == _curent_hovered_item:
		return 
	
	if _curent_hovered_item:
		_curent_hovered_item._set_hovered(false)
	
	_curent_hovered_item = hovered_item
	
	if _curent_hovered_item:
		_curent_hovered_item._set_hovered(true)
	
	queue_redraw_table()


## Adds a canvas item RID to the clear queue
func _canvas_add_clear_queue(p_item: RID) -> void:
	_canvas_clear_queue.add(p_item)


## Removes an item from the clear queue
func _canvas_remove_clear_queue(p_item: RID) -> void:
	_canvas_clear_queue.remove(p_item)


## Called when the select box is moved
func _on_select_box_selection_updated(p_selection: Rect2) -> void:
	if Input.is_key_pressed(KEY_ALT):
		return
	
	var control_pressed: bool = Input.is_key_pressed(KEY_CTRL)
	var shift_pressed: bool = Input.is_key_pressed(KEY_SHIFT)
	
	var flip_x: bool = p_selection.position.x < _select_box.get_start_point().x
	var flip_y: bool = p_selection.position.y < _select_box.get_start_point().y
	
	if not control_pressed:
		deselect_all()
	
	#p_selection.position -= _get_scroll_offset()
	
	if get_table_rect().intersects(p_selection):
		for row_index: int in range(_rows.size() - 1, -1, -1) if flip_y else range(_rows.size()):
			var row: Row = _rows[row_index]
			var cells: Array = row.get_cells().values()
			
			for cell_index: int in range(cells.size() - 1, -1, -1) if flip_x else range(cells.size()):
				var cell: Cell = cells[cell_index]
				
				if cell.is_visable() and p_selection.intersects(cell.get_visable_rect(_get_scroll_offset())):
					cell.set_selected(not shift_pressed)
	
	if get_row_headers_rect().intersects(p_selection):
		for row_index: int in range(_rows.size() - 1, -1, -1) if flip_y else range(_rows.size()):
			var row: Row = _rows[row_index]
			
			if row.is_visable() and p_selection.intersects(row.get_headder_rect(_get_scroll_offset())):
				row.set_selected(not shift_pressed)
	
	if get_column_headers_rect().intersects(p_selection):
		for column_index: int in range(_columns.size() - 1, -1, -1) if flip_x else range(_columns.size()):
			var column: Column = _columns[column_index]
			
			if column.is_visable() and p_selection.intersects(column.get_headder_rect(_get_scroll_offset())):
				column.set_selected(not shift_pressed)


## Called when this table is resized
func _on_canvas_resized() -> void:
	if not is_node_ready():
		return
	
	_update_scroll_bars()


## Called for all input events on the canvas
func _on_canvas_gui_input(p_event: InputEvent) -> void:
	if p_event is InputEventMouseMotion:
		_handle_mouse_motion(p_event)
	
	elif p_event is InputEventMouseButton and p_event.is_pressed():
		_handle_mouse_button_down(p_event)
	
	elif p_event is InputEventMouseButton and p_event.is_released():
		_handle_mouse_button_up(p_event)


## Handles an InputEventMouseMotion event
func _handle_mouse_motion(p_event: InputEventMouseMotion) -> void:
	_hover_item_at_position(p_event.position)
	
	match p_event.button_mask:
		MOUSE_BUTTON_MASK_LEFT when p_event.is_alt_pressed():
			if not is_instance_valid(_active_mouse_resize_column):
				_active_mouse_resize_column = get_column_at_position(p_event.position)
			
			if is_instance_valid(_active_mouse_resize_column):
				_active_mouse_resize_column.set_width(
					_active_mouse_resize_column.get_width() + p_event.relative.x
				)
		
		MOUSE_BUTTON_MASK_RIGHT when p_event.is_alt_pressed():
			_handle_right_click_reset(p_event)


## Handles an InputEventMouseButton event, when mouse button is pressed
func _handle_mouse_button_down(p_event: InputEventMouseButton) -> void:
	match p_event.button_index:
		MOUSE_BUTTON_LEFT when p_event.is_alt_pressed():
			_active_mouse_resize_column = get_column_at_position(p_event.position)
		
		MOUSE_BUTTON_LEFT when not p_event.is_alt_pressed():
			_select_item_at_position(p_event.position)
		
		MOUSE_BUTTON_RIGHT when p_event.is_alt_pressed():
			_handle_right_click_reset(p_event)
			
		MOUSE_BUTTON_RIGHT when not p_event.is_alt_pressed():
			_handle_right_click_edit(p_event)
		
		MOUSE_BUTTON_WHEEL_DOWN:
			set_scroll(get_scroll() + Vector2(0, SCROLL_STEP.y))
		
		MOUSE_BUTTON_WHEEL_UP:
			set_scroll(get_scroll() - Vector2(0, SCROLL_STEP.y))
		
		MOUSE_BUTTON_WHEEL_LEFT:
			set_scroll(get_scroll() - Vector2(SCROLL_STEP.x, 0))
		
		MOUSE_BUTTON_WHEEL_RIGHT:
			set_scroll(get_scroll() + Vector2(SCROLL_STEP.y, 0))


## Handles an InputEventMouseButton event, when mouse button is released
func _handle_mouse_button_up(p_event: InputEventMouseButton) -> void:
	match p_event.button_index:
		MOUSE_BUTTON_LEFT when p_event.is_alt_pressed():
			_active_mouse_resize_column = null


## Handles a right click event for resetting the size of a TableItem
func _handle_right_click_reset(p_event: InputEventMouse) -> void:
	var column: Column = get_column_at_position(p_event.position)
	
	if not is_instance_valid(column):
		return
	
	column.reset_width()


## Handles a right click event for edting the current selected Cells
func _handle_right_click_edit(p_event: InputEventMouse) -> void:
	var item: TableItem = get_item_at_position(p_event.position)
		
	if get_selection_size() == 1 and not Input.is_key_pressed(KEY_CTRL):
		deselect_all()
	
	if is_instance_valid(item) and not item.is_seleced():
		item.set_selected(true, Input.is_key_pressed(KEY_SHIFT))
	
	edit_selected()


## Called when the mouse exits the canvas
func _on_canvas_mouse_exited() -> void:
	if not is_instance_valid(_curent_hovered_item):
		return
	
	_curent_hovered_item._set_hovered(false)
	_curent_hovered_item = null
	
	queue_redraw_table()


## Called when the scroll position is changed on the VScrollBar
func _on_v_scroll_bar_value_changed(_p_value: float) -> void:
	queue_redraw_table()


## Called when the scroll position is changed on the HScrollBar
func _on_h_scroll_bar_value_changed(_p_value: float) -> void:
	queue_redraw_table()


## Base class for all items rendered in this Table
class TableItem extends Object:
	## The table this TableItem is apart of
	var _table: Table2 
	
	## True if this TableItem is selected
	var _is_selected: bool = false
	
	## True if this TableItem is hovered
	var _is_hovered: bool = false
	
	## True if this TableItem is visable
	var _is_visable: bool = true
	
	
	## Returns the Table this TableItem is apart of
	func get_table() -> Table2:
		return _table
	
	
	## Sets the selected state on this TableItem
	## Selection is done in reverse order if p_reverse is true
	func set_selected(p_selected: bool, p_reverse: bool = false) -> void:
		_is_selected = p_selected
	
	
	## Sets the visability state of this TableItem
	func set_visable(p_visable: bool) -> TableItem:
		_is_visable = p_visable
		return self
	
	
	## Returns true if this TableItem is selected
	func is_seleced() -> bool:
		return _is_selected
	
	
	## Returns true if this TableItem is hovered
	func is_hovered() -> bool:
		return _is_hovered
	
	
	## Returns true if this TableItem is visable
	func is_visable() -> bool:
		return _is_visable
	
	
	## Sets the table this TableItem is apart of
	func _set_table(p_table: Table2) -> void:
		_table = p_table
	
	
	## Sets the selected state
	func _set_selected(p_selected: bool) -> void:
		_is_selected = p_selected
	
	
	## Sets the hovered state
	func _set_hovered(p_hovered: bool) -> void:
		_is_hovered = p_hovered
	
	
	## Sets the visable state
	func _set_visable(p_visable: bool) -> void:
		_is_visable = p_visable
	
	
	## Handle deletion
	func _delete() -> void:
		return


## Class to repersent a Row in the table
class Row extends TableItem:
	## ID number of this Row
	var _index: int = 0
	
	## Height of this Row
	var _height: int = 30
	
	## Position of this row in local space y
	var _position: int  = 0
	
	## Border color for row borders
	var _border_color: Color = Color(0.29, 0.29, 0.29, 1.0)
	
	## All cells in this Row
	var _cells: Dictionary[Column, Cell]
	
	## Set to store all selected cells in this row
	var _selected_cells: Set = Set.new()
	
	## RID for the canvas used to clip the title
	var _clip_canvas: RID
	
	## RID for the canvas used to draw the title
	var _draw_canvas: RID
	
	
	## init
	func _init(
		p_table: Table2,
		p_index: int,
		p_height: int = _height,
		p_position: int = _position
	) -> void:
		_table = p_table
		_index = p_index
		_height = p_height
		_position = p_position
		
		_clip_canvas = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(_clip_canvas, _table._canvas.get_canvas_item())
		RenderingServer.canvas_item_set_canvas_group_mode(
			_clip_canvas,
			RenderingServer.CANVAS_GROUP_MODE_CLIP_ONLY
		)
		
		_draw_canvas = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(_draw_canvas, _clip_canvas)
	
	
	## Returns, or creates then returns the cell in the given column
	func get_or_create_cell(p_column: Column) -> Cell:
		if _cells.has(p_column):
			return _cells[p_column]
		
		var new_cell: Cell = Cell.new()
		
		add_cell(new_cell, p_column)
		return new_cell
	
	
	## Adds a cell at the given column, must be a new cell
	func add_cell(p_cell: Cell, p_column: Column) -> bool:
		if _cells.has(p_column) or p_cell.get_row() or p_cell.get_column():
			return false
		
		p_cell._set_row(self)
		p_cell._set_column(p_column)
		p_cell._set_table(_table)
		
		_cells[p_column] = p_cell
		
		_table.queue_redraw_table()
		_table.queue_sort()
		return true
	
	
	## Removes a cell from the given column, the cell will be freeded from memeroy
	func remove_cell(p_cell: Cell) -> bool:
		if not _cells.has(p_cell):
			return false
		
		_cells.erase(p_cell)
		p_cell._delete()
		
		_table.queue_redraw_table()
		_table.queue_sort()
		
		return true
	
	
	## Loads data into this row, formated as Column: Data, can be SettingsModules
	func load_data(p_data: Dictionary[Column, Variant]) -> Row:
		for column: Column in p_data:
			if column.get_table() != _table:
				continue
			
			var cell: Cell = get_or_create_cell(column)
			var data: Variant = p_data[column]
			
			if data is SettingsModule:
				cell.use_settings_module(data)
			else:
				cell.set_value(type_convert(data, TYPE_STRING))
		
		return self
	
	
	## Sets the index of this row, ie: moves the row to the given index in the table
	func set_index(p_index: int) -> Row:
		_table.set_row_index(self, p_index)
		return self
	
	
	## Sets the height of this row in pixels
	func set_height(p_height: int) -> Row:
		_table.set_row_height(self, p_height)
		return self
	
	
	## Sets the border color
	func set_border_color(p_color: Color) -> Row:
		_border_color = p_color
		return self 
	
	
	## Sets the selected state of all the Cells in this Row
	func set_selected(p_selected: bool, p_reverse: bool = false) -> void:
		var cell_range: Array
		
		if p_reverse:
			cell_range = range(_cells.size() -1, -1, -1)
		else:
			cell_range = range(_cells.size())
		
		for cell_index: int in cell_range:
			var cell: Cell = _cells.values()[cell_index]
			if is_instance_valid(cell) and cell.is_visable():
				cell.set_selected(p_selected, p_reverse)
	
	
	## Returns the index number of this row
	func get_index() -> int:
		return _index
	
	
	## Returns the height in px of this column
	func get_height() -> int:
		return _height
	
	
	## Returns the border color
	func get_border_color() -> Color:
		return _border_color
	
	
	## Returns the vertical positions in pixels this row starts, top left cornor
	func get_position() -> int:
		return _position
	
	
	## Returns all the Cells in this row, keyed by thier Column
	func get_cells() -> Dictionary[Column, Cell]:
		return _cells.duplicate()
	
	
	## Returns the Cell at the given Column, or null
	func get_cell_at_column(p_column: Column) -> Cell:
		return _cells.get(p_column, null)
	
	
	## Returns all the selected cells in this row
	func get_selected_cells() -> Array[Cell]:
		var selected: Array[Cell]
		
		selected.assign(_selected_cells.get_as_array())
		return selected
	
	
	## Returns the Rect2 for all of this row's cells
	func get_rect(p_scroll: Vector2 = Vector2.ZERO) -> Rect2:
		var x_offset: int = _table.ROW_HEADDER_WIDTH + (_table.MARGIN * 2)
		return Rect2(
			Vector2(
				x_offset,
				_position
			) + p_scroll,
			Vector2(
				_table.get_table_size().x - x_offset,
				_height
			)
		).abs()
	
	
	## Returns the Rect2 for the headder
	func get_headder_rect(p_scroll: Vector2 = Vector2.ZERO) -> Rect2:
		return Rect2(
			Vector2(
				0,
				_position + p_scroll.y
			),
			Vector2(
				_table.ROW_HEADDER_WIDTH,
				_height
			)
		).abs()
	
	
	## Returns a Rect2 containing the visible portion of this row on the screen
	func get_visable_rect(p_scroll: Vector2 = Vector2.ZERO) -> Rect2:
		return get_rect(p_scroll).intersection(_table.get_table_rect())
	
	
	## Returns a Rect2 containing the visable portion of the row header on screen
	func get_visable_header_rect(p_scroll: Vector2 = Vector2.ZERO) -> Rect2:
		return get_headder_rect(p_scroll).intersection(_table.get_row_headers_rect())
	
	
	## Returns the Rect2 for the full row, including the header
	func get_full_rect(p_scroll: Vector2 = Vector2.ZERO) -> Rect2:
		var headder_rect: Rect2 = get_headder_rect(p_scroll)
		return Rect2(
			headder_rect.position, 
			get_rect(p_scroll).size.clamp(headder_rect.size, Vector2.INF)
		)
	
	
	## Returns true if any cells are selected in this row
	func is_any_selected() -> bool:
		return bool(_selected_cells.size())
	
	
	## Returns true if all cells are selected in this row
	func is_seleced() -> bool:
		return _selected_cells.size() == _cells.size()
	
	
	## Sets the index of this row
	func _set_index(p_index: int) -> void:
		_index = p_index
	
	
	## Sets the height of this row
	func _set_height(p_height: int) -> void:
		_height = p_height
	
	
	## Sets the position of this row
	func _set_position(p_position: int) -> void:
		_position = p_position
	
	
	## Adds or removes the given cell from the selected cells in this row
	func _set_cell_selected(p_cell: Cell, p_selected: bool) -> void:
		if p_selected:
			_selected_cells.add(p_cell)
		else:
			_selected_cells.remove(p_cell)
	
	
	## init
	func _draw(p_canvas: CanvasItem, p_scroll: Vector2 = Vector2.ZERO) -> void:
		RenderingServer.canvas_item_clear(_clip_canvas)
		RenderingServer.canvas_item_clear(_draw_canvas)
		
		var rect: Rect2 = get_rect(p_scroll)
		var visable_rect: Rect2 = get_visable_rect(p_scroll)
		
		if not get_full_rect(p_scroll).get_area():
			return
		
		var header_rect: Rect2 = get_headder_rect(p_scroll)
		var visable_header_rect: Rect2 = get_visable_header_rect(p_scroll)
		
		var table_rect: Rect2 = _table.get_table_rect()
		var local_header_rect: Rect2 = Rect2(Vector2.ZERO, header_rect.size)
		
		var font_size: int = _table.get_font_size()
		var font_pos: Vector2 = local_header_rect.position + Vector2(
			0, 
			_height/2 + font_size / 2
		) + _table.get_font_margin()
		
		
		# Move clipper to visual cell position
		RenderingServer.canvas_item_set_transform(
			_clip_canvas, 
			Transform2D.IDENTITY.translated(
				visable_header_rect.position
			)
		)
		
		# Draw the mask to match visual size
		RenderingServer.canvas_item_add_rect(
			_clip_canvas, 
			Rect2(
				Vector2.ZERO, 
				visable_header_rect.size
			), Color.WHITE
		)
		
		# Align draw canvas
		RenderingServer.canvas_item_set_transform(
			_draw_canvas, 
			Transform2D.IDENTITY.translated(
				header_rect.position - visable_header_rect.position
			)
		)
		
		_table.get_font().draw_string(
			_draw_canvas,
			font_pos,
			str(_index),
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			font_size, 
			_table.FONT_COLOR
		)
		
		if is_any_selected():
			RenderingServer.canvas_item_add_rect(
				_draw_canvas, local_header_rect, _table.ROW_HILIGHT_COLOR
			)
		
		if _is_hovered:
			RenderingServer.canvas_item_add_rect(
				_draw_canvas, local_header_rect, _table.CELL_HOVER_COLOR
			)
		
		for cell: Cell in _cells.values():
			cell._draw(p_scroll)
		
		if (
			_border_color != Color.TRANSPARENT
			and _index != _table.get_num_rows() -1
			and visable_rect.end.y < table_rect.end.y
		):
			p_canvas.draw_line(
				Vector2(
					visable_rect.position.x,
					rect.position.y + _height,
				),
				Vector2(
					visable_rect.end.x,
					rect.position.y + _height
				),
				_border_color
			)
	
	
	## Cleanup before deletion
	func _delete() -> void:
		_selected_cells.clear()
		
		RenderingServer.canvas_item_clear(_clip_canvas)
		RenderingServer.canvas_item_clear(_draw_canvas)
		
		for cell: Cell in _cells.values():
			cell._delete()
			cell.free()


## Class to repersent a Column in in the table
class Column extends TableItem:
	## index of this column
	var _index: int = 0
	
	## Width of this Column
	var _width: int = 100
	
	## Position of this column in local space x
	var _position: int = 0
	
	## The title of this Column
	var _title: String
	
	## True if the colum width should be changed to fit the title
	var _auto_title_width: bool = true
	
	## Border color for coloumn lines
	var _border_color: Color = Color(0.29, 0.29, 0.29, 1.0)
	
	## Set for all selected cells in this Column
	var _selected_cells: Set = Set.new(TYPE_OBJECT)
	
	## RID for the canvas used to clip the title
	var _clip_canvas: RID
	
	## RID for the canvas used to draw the title
	var _draw_canvas: RID
	
	
	## init
	func _init(
		p_table: Table2,
		p_index: int, 
		p_width: int = _width, 
		p_position: int = _position,
		p_title: String = _title,
	) -> void:
		_table = p_table
		_index = p_index
		_width = p_width
		_position = p_position
		_title = p_title
		
		_clip_canvas = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(_clip_canvas, _table._canvas.get_canvas_item())
		RenderingServer.canvas_item_set_canvas_group_mode(
			_clip_canvas,
			RenderingServer.CANVAS_GROUP_MODE_CLIP_ONLY
		)
		
		_draw_canvas = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(_draw_canvas, _clip_canvas)
	
	
	## Resets the width of this Column. 
	## if auto_title_width == true, the width will match the title width, else default colum width
	func reset_width() -> void:
		if _auto_title_width:
			_match_width_to_title()
		else:
			set_width(_table.COLUMN_WIDTH)
	
	
	## Sets the index of this column, moves the column to that index
	func set_index(p_index: int) -> Column:
		_table.set_column_index(self, p_index)
		return self
	
	
	## Sets the width in pixels of this column
	func set_width(p_width: int) -> Column:
		p_width = clamp(p_width, COLUMN_MIN_WIDTH, INF)
		
		_table.set_column_width(self, p_width)
		return self
	
	
	## Sets the title of this column
	func set_title(p_title: String) -> Column:
		_title = p_title
		
		if _auto_title_width:
			_match_width_to_title()
		
		_table.queue_redraw_table()
		return self
	
	
	## Sets the auto title width state. if true, width will change to fit the title
	func set_auto_title_width(p_auto: bool) -> Column:
		_auto_title_width = p_auto
		return self
	
	
	## Sets the border color
	func set_border_color(p_color: Color) -> Column:
		_border_color = p_color
		
		_table.queue_redraw_table()
		return self
	
	
	## Sets the visable state of this Column
	func set_visable(p_visable: bool) -> Column:
		if p_visable != _is_visable:
			_table.set_column_visable(self, p_visable)
		
		return self
	
	
	## Sets the selected state of all cells in this column
	func set_selected(p_selected: bool, p_reverse: bool = false) -> void:
		var row_range: Array
		
		if p_reverse:
			row_range = range(_table.get_num_rows() -1, -1, -1) 
		else:
			row_range = range(_table.get_num_rows())
		
		for row_index: int in row_range:
			var cell: Cell = _table.get_row(row_index).get_cell_at_column(self)
			if is_instance_valid(cell) and cell.is_visable():
				cell.set_selected(p_selected, p_reverse)
	
	
	## Gets the index of this Column
	func get_index() -> int:
		return _index
	
	
	## Gets the width of this Column
	func get_width() -> int:
		return _width
	
	
	## Returns the title of this Column
	func get_title() -> String:
		return _title
	
	
	## Returns the auto title width state
	func get_auto_title_width() -> bool:
		return _auto_title_width
	
	
	## Returns the border color
	func get_border_color() -> Color:
		return _border_color
	
	
	## Returns the horisontal position of this column in pixels
	func get_position() -> int:
		return _position
	
	
	## Returns all the selected cells in this column
	func get_selected_cells() -> Array[Cell]:
		var selected: Array[Cell]
		
		selected.assign(_selected_cells.get_as_array())
		return selected
	
	
	## Returns the Rect2 of this Column
	func get_rect(p_scroll: Vector2 = Vector2.ZERO) -> Rect2:
		var y_offset: int = _table.COLUMN_HEADDER_HEIGHT + (_table.MARGIN * 2)
		
		return Rect2(
			Vector2(
				_position,
				y_offset
			) + Vector2(
				0.0 if is_pinned() else p_scroll.x,
				p_scroll.y
			),
			Vector2(
				_width,
				_table.get_table_size().y - y_offset
			)
		).abs()
	
	
	## Returns the Rect2 for the column headder
	func get_headder_rect(p_scroll: Vector2 = Vector2.ZERO) -> Rect2:
		return Rect2(
			Vector2(
				_position + (0.0 if is_pinned() else p_scroll.x), 
				0
			),
			Vector2(
				_width,
				_table.COLUMN_HEADDER_HEIGHT
			)
		).abs()
	
	
	## Returns a Rect2 containing the visible portion of this column on the screen
	func get_visable_rect(p_scroll: Vector2 = Vector2.ZERO) -> Rect2:
		var visable: Rect2 = get_rect(p_scroll).intersection(_table.get_table_rect())
		
		if not is_pinned():
			var difference: float = _table.get_pinned_position() - visable.position.x
			
			if difference > 0:
				visable.position.x += difference
				visable.size.x = max(visable.size.x - difference, 0.0)
		
		return visable
	
	
	## Returns a Rect2 containing the visable portion of this columns header
	func get_header_visable_rect(p_scroll: Vector2 = Vector2.ZERO) -> Rect2:
		var visable: Rect2 = get_headder_rect(p_scroll).intersection(_table.get_column_headers_rect())
		
		if not is_pinned():
			var difference: float = _table.get_pinned_position() - visable.position.x
			
			if difference > 0:
				visable.position.x += difference
				visable.size.x = max(visable.size.x - difference, 0.0)
		
		return visable
	
	
	## Returns the Rect2 for the whole column, including the header
	func get_full_rect(p_scroll: Vector2 = Vector2.ZERO) -> Rect2:
		var headder_rect: Rect2 = get_headder_rect(p_scroll)
		return Rect2(
			headder_rect.position, 
			get_rect(p_scroll).size.clamp(headder_rect.size, Vector2.INF)
		)
	
	
	## Returns true if any cells are selected in this column
	func is_any_selected() -> bool:
		return bool(_selected_cells.size())
	
	
	## Returns true if this column is pinned. or is behind a pinned column
	func is_pinned() -> bool:
		var pinned: Column = _table.get_pinned_column()
		return is_instance_valid(pinned) and pinned.get_index() >= _index
	
	
	## Returns true if all cells are selected in this column
	func is_seleced() -> bool:
		return _selected_cells.size() == _table.get_num_rows()
	
	
	## Sets the index of this column
	func _set_index(p_index: int) -> void:
		_index = p_index
	
	
	## Sets the width of this column
	func _set_width(p_width: int) -> void:
		_width = p_width
	
	
	## Sets the position of this column
	func _set_position(p_position: int) -> void:
		_position = p_position
	
	
	## Sets the visabile state of this column
	func _set_visable(p_visable: bool) -> void:
		super._set_visable(p_visable)
		
		if not p_visable:
			_clear_canvas()
	
	
	## Adds or removes the given cell from the selected cells in this column
	func _set_cell_selected(p_cell: Cell, p_selected: bool) -> void:
		if p_selected:
			_selected_cells.add(p_cell)
		else:
			_selected_cells.remove(p_cell)
	
	
	## Sets the width of this column to match the width needed to draw the title
	func _match_width_to_title() -> void:
		var font: Font = _table.get_font()
		var text_size: Vector2 = font.get_string_size(
			_title,
			HORIZONTAL_ALIGNMENT_CENTER,
			-1,
			_table.get_font_size()
		)
		var width_margin: int = _table.get_font_margin().x * 2
		set_width(max(text_size.x + width_margin, _table.COLUMN_MIN_AUTO_WIDTH))
	
	
	## Clears both canvases
	func _clear_canvas() -> void:
		RenderingServer.canvas_item_clear(_clip_canvas)
		RenderingServer.canvas_item_clear(_draw_canvas)
	
	
	## draw
	func _draw(p_canvas: CanvasItem, p_scroll: Vector2 = Vector2.ZERO) -> void:
		_clear_canvas()
		
		var rect: Rect2 = get_rect(p_scroll)
		var visable_rect: Rect2 = get_visable_rect(p_scroll)
		
		if not get_full_rect(p_scroll).get_area():
			return
		
		var header_rect: Rect2 = get_headder_rect(p_scroll)
		var visable_header_rect: Rect2 = get_header_visable_rect(p_scroll)
		
		var table_rect: Rect2 = _table.get_table_rect()
		var local_header_rect: Rect2 = Rect2(Vector2.ZERO, header_rect.size)
		
		# Move clipper to visual cell position
		RenderingServer.canvas_item_set_transform(
			_clip_canvas, 
			Transform2D.IDENTITY.translated(
				visable_header_rect.position
			)
		)
		
		# Draw the mask to match visual size
		RenderingServer.canvas_item_add_rect(
			_clip_canvas, 
			Rect2(
				Vector2.ZERO, 
				visable_header_rect.size
			), Color.WHITE
		)
		
		# Align draw canvas
		RenderingServer.canvas_item_set_transform(
			_draw_canvas, 
			Transform2D.IDENTITY.translated(
				header_rect.position - visable_header_rect.position
			)
		)
		
		if _title:
			var font_size: int = _table.get_font_size()
			var font_pos: Vector2 = local_header_rect.position + Vector2(
				0, 
				local_header_rect.size.y/2 + font_size / 2
			) + _table.get_font_margin()
			
			_table.get_font().draw_string(
				_draw_canvas,
				font_pos,
				_title,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1, 
				font_size, 
				_table.FONT_COLOR
			)
		
		if is_any_selected():
			RenderingServer.canvas_item_add_rect(
				_draw_canvas, local_header_rect, _table.ROW_HILIGHT_COLOR
			)
		
		if _is_hovered:
			RenderingServer.canvas_item_add_rect(
				_draw_canvas, local_header_rect, _table.CELL_HOVER_COLOR
			)
		
		if (
			_border_color != Color.TRANSPARENT
			and _index != _table.get_num_columns() -1
			and visable_rect.end.x < table_rect.end.x
		):
			var self_pinned: bool = _table.get_pinned_column() == self
			var thickness: int = _table.PINNED_BORDER_WIDTH if self_pinned else 1
			
			rect.position + Vector2(_width, 0)
			rect.position + Vector2(_width, rect.size.y)
			
			p_canvas.draw_line(
				Vector2(
					rect.position.x + _width - thickness + 1,
					visable_rect.position.y
				),
				Vector2(
					rect.position.x + _width - thickness + 1,
					visable_rect.end.y
				),
				_border_color, 
				thickness
			)
	
	
	## Cleanup before deletion
	func _delete() -> void:
		_selected_cells.clear()
		_clear_canvas()


## Class to repersent a cell in Row
class Cell extends TableItem:
	## The row this Cell is in
	var _row: Row
	
	## The Column this Cell is in
	var _column: Column
	
	## String value of this Cell
	var _value: String = ""
	
	## The SettingsModule displayed in this Cell, if any
	var _settings_module: SettingsModule
	
	## Background color of this Cell
	var _bg_color: Color = Color.TRANSPARENT
	
	## Border color
	var _border_color: Color = Color.TRANSPARENT
	
	## Border width in px
	var _border_width: int = 0
	
	## RID for the canvas used to clip the cell
	var _clip_canvas: RID
	
	## RID for the canvas used to draw the cell
	var _draw_canvas: RID
	
	
	## init
	func _init(
		p_value: String = _value, 
		p_bg_color: Color = _bg_color, 
		p_border_color: Color = _border_color,
		p_border_width: int = _border_width
	) -> void:
		_value = p_value
		_bg_color = p_bg_color
		_border_color = p_border_color
		_border_width = p_border_width
	
	
	## Sets this Cell to display the value of a SettingsModule
	## if p_no_value_change == true, the value of this cell will not be changed
	## used when deleting a cell to avoid unwanted resort calls
	func use_settings_module(p_settings_module: SettingsModule, p_no_value_change: bool = false) -> Cell:
		if is_instance_valid(_settings_module):
			_settings_module.unsubscribe(_on_settings_module_value_changed)
			_settings_module.disconnect_name_signal(_on_settings_module_name_changed)
		
		_settings_module = p_settings_module
		
		if p_no_value_change:
			return
		
		if is_instance_valid(_settings_module):
			_settings_module.subscribe(_on_settings_module_value_changed)
			_settings_module.connect_name_signal(_on_settings_module_name_changed)
			
			set_value(_settings_module.get_value_string())
		else:
			set_value("")
		
		return self
	
	
	## Sets the value of this Cell
	func set_value(p_value: String) -> Cell:
		_value = p_value
		
		if is_instance_valid(_table) and _table.get_sort_column() == _column:
			_table.queue_sort()
		
		_queue_redraw()
		return self
	
	
	## Sets the cell background color
	func set_bg_color(p_bg_color: Color) -> Cell:
		_bg_color = p_bg_color
		
		_queue_redraw()
		return self
	
	
	## Sets the cell border color
	func set_border_color(p_border_color: Color) -> Cell:
		_border_color = p_border_color
		
		_queue_redraw()
		return self
	
	
	## Sets the border width in px
	func set_border_width(p_border_width: int) -> Cell:
		_border_width = p_border_width
		
		_queue_redraw()
		return self
	
	
	## Sets the selected state
	func set_selected(p_selected: bool, p_reverse: bool = false) -> void:
		if is_instance_valid(_table):
			_table.set_cell_selected(self, p_selected)
	
	
	## Returns the SettingsModule displayed by this cell, or null
	func get_settings_module() -> SettingsModule:
		return _settings_module
	
	
	## Returns the value of this cell
	func get_value() -> String:
		return _value
	
	
	## Returns the background color of this cell
	func get_bg_color() -> Color:
		return _bg_color
	
	
	## Returns the border color of this cell
	func get_border_color() -> Color:
		return _border_color
	
	
	## Returns the border width in pixels
	func get_border_width() -> int:
		return _border_width
	
	
	## Returns the selected state
	func get_selected() -> bool:
		return _is_selected
	
	
	## Returns a Rect2 with the position and size of this cell
	func get_rect(p_scroll: Vector2 = Vector2.ZERO) -> Rect2:
		return _column.get_rect(p_scroll).intersection(_row.get_rect(p_scroll))
	
	
	## Returns the Rect2 inclosing the visable portion of this Cell on the screen
	func get_visable_rect(p_scroll: Vector2 = Vector2.ZERO) -> Rect2:
		return _row.get_visable_rect(p_scroll).intersection(_column.get_visable_rect(p_scroll))
	
	
	## Returns the Table this Cell is in
	func get_table() -> Table2:
		return _table
	
	
	## Returns the Row this Cell is in
	func get_row() -> Row:
		return _row
	
	
	## Returns the Column this Cell is in
	func get_column() -> Column:
		return _column
	
	
	## Returns the selected state of this Cell
	func is_seleced() -> bool:
		return _is_selected
	
	
	## Returns true if this Cell is visable
	func is_visable() -> bool:
		return _column.is_visable() and _row.is_visable()
	
	
	## Returns true if this Cell is displaying a SettingsModule
	func is_using_settings_module() -> bool:
		return is_instance_valid(_settings_module)
	
	
	## Sets the selected state
	func _set_selected(p_selected: bool) -> void:
		_is_selected = p_selected
		
		_row._set_cell_selected(self, p_selected)
		_column._set_cell_selected(self, p_selected)
	
	
	## Sets the parent row
	func _set_row(p_row: Row) -> void:
		_row = p_row
	
	
	## Sets the parent column
	func _set_column(p_column: Column) -> void:
		_column = p_column
	
	
	## Sets the parent table
	func _set_table(p_table: Table2) -> void:
		_table = p_table
		
		_clip_canvas = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(_clip_canvas, _table._canvas.get_canvas_item())
		RenderingServer.canvas_item_set_canvas_group_mode(
			_clip_canvas,
			RenderingServer.CANVAS_GROUP_MODE_CLIP_ONLY
		)
		
		_draw_canvas = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(_draw_canvas, _clip_canvas)
	
	
	## Queue redraw the table if its valid
	func _queue_redraw() -> void:
		if is_instance_valid(_table):
			_table.queue_redraw_table()
	
	
	## draw
	func _draw(p_scroll: Vector2 = Vector2.ZERO) -> void:
		RenderingServer.canvas_item_clear(_clip_canvas)
		RenderingServer.canvas_item_clear(_draw_canvas)
		
		var cell_rect: Rect2 = get_rect(p_scroll)
		var visable_rect: Rect2 = get_visable_rect(p_scroll)
		var local_rect: Rect2 = Rect2(Vector2.ZERO, cell_rect.size)
		
		if not cell_rect or not is_visable():
			return
		
		var font_size: int = _table.get_font_size()
		var font_pos: Vector2 = local_rect.position + Vector2(
			0, 
			local_rect.size.y/2 + font_size / 2
		) + _table.get_font_margin()
		
		# Move clipper to visual cell position
		RenderingServer.canvas_item_set_transform(
			_clip_canvas, 
			Transform2D.IDENTITY.translated(
				visable_rect.position
			)
		)
		
		# Draw the mask to match visual size
		RenderingServer.canvas_item_add_rect(
			_clip_canvas, 
			Rect2(
				Vector2.ZERO, 
				visable_rect.size
			), Color.WHITE
		)
		
		# Align draw canvas
		RenderingServer.canvas_item_set_transform(
			_draw_canvas, 
			Transform2D.IDENTITY.translated(
				cell_rect.position - visable_rect.position
			)
		)
		
		if _is_selected:
			RenderingServer.canvas_item_add_rect(
				_draw_canvas, local_rect, _table.CELL_SELECT_COLOR
			)
		
		if _is_hovered:
			RenderingServer.canvas_item_add_rect(
				_draw_canvas, local_rect, _table.CELL_HOVER_COLOR
			)
		
		if _row.is_any_selected() and not _is_selected:
			RenderingServer.canvas_item_add_rect(
				_draw_canvas, local_rect, _table.ROW_HILIGHT_COLOR
			)
		
		_table.get_font().draw_string(
			_draw_canvas, 
			font_pos, 
			_value, 
			HORIZONTAL_ALIGNMENT_FILL, 
			-1, 
			font_size, 
			_table.FONT_COLOR.lightened(
				_table.CELL_TEXT_SELECTED_LIGHTEN if _is_selected else 0.0
			)
		)
	
	
	## Cleanup before deletion
	func _delete() -> void:
		if _is_selected:
			set_selected(false)
		
		if is_instance_valid(_settings_module):
			use_settings_module(null, true)
		
		RenderingServer.canvas_item_clear(_clip_canvas)
		RenderingServer.canvas_item_clear(_draw_canvas)
	
	
	## Called when the settings module value is changed
	func _on_settings_module_value_changed(...p_args: Array) -> void:
		set_value(_settings_module.get_value_string())
	
	
	## Called when the name of a settings module value is changed
	func _on_settings_module_name_changed(p_name: String) -> void:
		set_value(p_name)
