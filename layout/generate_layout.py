# generate_layout.py
import os
import re
import gdspy

def parse_floorplan(floorplan_path):
    clusters = {}
    if not os.path.exists(floorplan_path):
        print(f"[WARNING] Floorplan file {floorplan_path} not found. Using default placements.")
        return clusters
        
    with open(floorplan_path, 'r') as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith('#'):
                continue
            if line.startswith('CLUSTER'):
                # Format: CLUSTER <primary_reg> <shadow_reg> X=<x> Y=<y> W=<w> H=<h>
                parts = line.split()
                primary = parts[1]
                shadow = parts[2]
                x_val = 20.0
                y_val = 40.0
                for p in parts[3:]:
                    if p.startswith('X='):
                        x_val = float(p.split('=')[1])
                    elif p.startswith('Y='):
                        y_val = float(p.split('=')[1])
                clusters[primary] = {'x': x_val, 'y': y_val, 'shadow': shadow}
    return clusters

def parse_netlist(netlist_path):
    if not os.path.exists(netlist_path):
        raise FileNotFoundError(f"Gate-level netlist {netlist_path} not found. Run Yosys first.")
        
    with open(netlist_path, 'r') as f:
        content = f.read()
    
    # Strip comments
    content = re.sub(r'//.*', '', content)
    content = re.sub(r'/\*.*?\*/', '', content, flags=re.DOTALL)
    
    # Parse instantiations: cell_type inst_name ( port_connections );
    # Allow ports to span multiple lines
    cell_pattern = re.compile(
        r'(\w+)\s+(\w+)\s*\((.*?)\)\s*;', 
        re.DOTALL
    )
    
    cells = []
    for match in cell_pattern.finditer(content):
        cell_type = match.group(1)
        inst_name = match.group(2)
        ports_str = match.group(3)
        
        # Skip module definitions or standard verilog keywords that might look similar
        if cell_type in ['module', 'input', 'output', 'wire', 'reg', 'assign', 'always', 'parameter']:
            continue
            
        # Parse individual port connections: .CLK(clk)
        port_pattern = re.compile(r'\.(\w+)\s*\(\s*([^)]+?)\s*\)')
        ports = {}
        for pm in port_pattern.finditer(ports_str):
            ports[pm.group(1)] = pm.group(2).strip()
            
        cells.append({
            'type': cell_type,
            'name': inst_name,
            'ports': ports
        })
        
    return cells

def generate_layout(netlist_path, floorplan_path, gds_output, def_output):
    print("[INFO] Parsing Floorplan and Netlist...")
    clusters = parse_floorplan(floorplan_path)
    cells = parse_netlist(netlist_path)
    
    # Layer definitions
    LAYER_NWELL    = 1
    LAYER_PDIFF    = 2
    LAYER_NDIFF    = 3
    LAYER_POLY     = 4
    LAYER_CONTACT  = 5
    LAYER_METAL1   = 6
    LAYER_VIA1     = 7
    LAYER_METAL2   = 8
    LAYER_BOUNDARY = 9

    # Standard Cell Dimensions (in microns)
    cell_height = 10.0
    cell_widths = {
        'sky130_fd_sc_hd__dfxtp_1': 8.0,
        'sky130_fd_sc_hd__inv_1'  : 2.0,
        'sky130_fd_sc_hd__buf_1'  : 3.0,
        'sky130_fd_sc_hd__and2_1' : 4.0,
        'sky130_fd_sc_hd__or2_1'  : 4.0,
        'sky130_fd_sc_hd__xor2_1' : 5.0,
        'sky130_fd_sc_hd__nand2_1': 3.0,
        'sky130_fd_sc_hd__nor2_1' : 3.0,
    }
    
    # Setup GDS Library and Cell
    lib = gdspy.GdsLibrary()
    layout_cell = gdspy.Cell('z80_core')
    lib.add(layout_cell)
    
    # Add Die boundary (300um x 300um)
    die_rect = gdspy.Rectangle((0, 0), (300.0, 300.0), layer=LAYER_BOUNDARY)
    layout_cell.add(die_rect)

    # 1. PLACE CELLS
    placed_cells = {}
    
    # Row tracking for combinational logic cells
    row_y = 140.0
    row_x = 20.0
    row_height = 15.0
    max_row_x = 280.0
    
    # Track cluster index for registers to distribute bits vertically
    reg_bit_counters = {}
    
    print("[INFO] Placing standard cells...")
    for cell in cells:
        ctype = cell['type']
        cname = cell['name']
        ports = cell['ports']
        
        cwidth = cell_widths.get(ctype, 4.0)
        
        # Check if cell is a register flip-flop
        is_register = False
        reg_name = None
        is_shadow = False
        
        # Extract connection to find register name (e.g. r_A[0] or r_A_prime[0])
        q_connection = ports.get('Q', '')
        
        # Match r_X[i] or r_X_prime[i]
        reg_match = re.match(r'r_(\w+)(_prime)?\[(\d+)\]', q_connection)
        if reg_match:
            is_register = True
            base_reg = reg_match.group(1)
            is_shadow = reg_match.group(2) is not None
            reg_name = f"r_{base_reg}"
            bit_idx = int(reg_match.group(3))
            
        if is_register and reg_name in clusters:
            # Place according to cluster floorplan
            cluster_info = clusters[reg_name]
            cx = cluster_info['x']
            cy = cluster_info['y']
            
            # Primary on the left, shadow on the right (side-by-side with 5um separation)
            if not is_shadow:
                cell_x = cx
            else:
                cell_x = cx + 8.0 # Tightly packed side-by-side!
                
            cell_y = cy + (bit_idx * 11.0) # Vertical spacing
        else:
            # Place in generic row area
            cell_x = row_x
            cell_y = row_y
            row_x += cwidth + 4.0 # spacing
            if row_x > max_row_x:
                row_x = 20.0
                row_y += row_height
                
        placed_cells[cname] = {
            'type': ctype,
            'name': cname,
            'x': cell_x,
            'y': cell_y,
            'width': cwidth,
            'height': cell_height,
            'ports': ports
        }

    # 2. DRAW CELL GEOMETRIES IN GDS
    print("[INFO] Drawing cell layouts in GDS...")
    for cname, info in placed_cells.items():
        cx = info['x']
        cy = info['y']
        cw = info['width']
        ch = info['height']
        ctype = info['type']
        
        # Bounding box
        bbox = gdspy.Rectangle((cx, cy), (cx + cw, cy + ch), layer=LAYER_BOUNDARY)
        layout_cell.add(bbox)
        
        # N-Well (upper half)
        nwell = gdspy.Rectangle((cx, cy + ch/2.0), (cx + cw, cy + ch), layer=LAYER_NWELL)
        layout_cell.add(nwell)
        
        # Power & Ground rails (Metal 1)
        vdd = gdspy.Rectangle((cx, cy + ch - 1.2), (cx + cw, cy + ch), layer=LAYER_METAL1)
        gnd = gdspy.Rectangle((cx, cy), (cx + cw, cy + 1.2), layer=LAYER_METAL1)
        layout_cell.add(vdd)
        layout_cell.add(gnd)
        
        # Diffusions (PMOS/NMOS active regions)
        pdiff = gdspy.Rectangle((cx + 0.5, cy + ch - 3.5), (cx + cw - 0.5, cy + ch - 2.0), layer=LAYER_PDIFF)
        ndiff = gdspy.Rectangle((cx + 0.5, cy + 2.0), (cx + cw - 0.5, cy + 3.5), layer=LAYER_NDIFF)
        layout_cell.add(pdiff)
        layout_cell.add(ndiff)
        
        # Draw Poly gates (red vertical bars)
        # Flip-flops have more complex structures, logic gates have gates matching width
        num_gates = 2 if 'dfxtp' in ctype else (2 if 'and' in ctype or 'or' in ctype else 1)
        gate_spacing = cw / (num_gates + 1)
        for i in range(num_gates):
            gate_x = cx + (i + 1) * gate_spacing
            poly_rect = gdspy.Rectangle((gate_x - 0.15, cy + 1.5), (gate_x + 0.15, cy + ch - 1.5), layer=LAYER_POLY)
            layout_cell.add(poly_rect)
            
            # Simple poly-to-metal contacts
            cont_rect = gdspy.Rectangle((gate_x - 0.25, cy + ch/2.0 - 0.25), (gate_x + 0.25, cy + ch/2.0 + 0.25), layer=LAYER_CONTACT)
            layout_cell.add(cont_rect)

    # 3. ROUTE NETS USING horizontal-trunk channel routing
    print("[INFO] Routing nets...")
    # Gather pin absolute coordinates for each net
    nets = {}
    
    # Helper to calculate relative pin location in standard cell
    def get_pin_offset(ctype, pin_name, cell_w, cell_h):
        if 'dfxtp' in ctype:
            if pin_name == 'CLK': return (2.0, 5.0)
            elif pin_name == 'D': return (4.0, 5.0)
            elif pin_name == 'Q': return (6.0, 5.0)
        elif 'and2' in ctype or 'or2' in ctype or 'xor2' in ctype or 'nand2' in ctype or 'nor2' in ctype:
            if pin_name == 'A': return (1.0, 3.5)
            elif pin_name == 'B': return (1.0, 6.5)
            elif pin_name in ['X', 'Y']: return (cell_w - 1.0, 5.0)
        elif 'inv' in ctype or 'buf' in ctype:
            if pin_name == 'A': return (0.5, 5.0)
            elif pin_name in ['Y', 'X']: return (cell_w - 0.5, 5.0)
        return (cell_w / 2.0, cell_h / 2.0)

    # Gather nets
    for cname, info in placed_cells.items():
        ctype = info['type']
        cx = info['x']
        cy = info['y']
        cw = info['width']
        ch = info['height']
        ports = info['ports']
        
        for pin_name, net_name in ports.items():
            if net_name == '1\'b0' or net_name == '1\'b1':
                continue # Skip static power nets for generic routing
                
            offset = get_pin_offset(ctype, pin_name, cw, ch)
            abs_x = cx + offset[0]
            abs_y = cy + offset[1]
            
            if net_name not in nets:
                nets[net_name] = []
            nets[net_name].append({
                'cell': cname,
                'pin': pin_name,
                'x': abs_x,
                'y': abs_y
            })

    routed_def_nets = []

    # Draw routed paths
    for net_name, pins in nets.items():
        if len(pins) < 2:
            continue
            
        # Calculate horizontal trunk line at average Y-coordinate
        sum_y = sum(p['y'] for p in pins)
        y_trunk = sum_y / len(pins)
        
        min_x = min(p['x'] for p in pins)
        max_x = max(p['x'] for p in pins)
        
        # Draw horizontal trunk wire on Layer 6 (Metal 1)
        trunk_path = gdspy.Rectangle((min_x, y_trunk - 0.2), (max_x, y_trunk + 0.2), layer=LAYER_METAL1)
        layout_cell.add(trunk_path)
        
        # Connect each pin to the trunk line vertically
        for pin in pins:
            px = pin['x']
            py = pin['y']
            
            # Vertical wire on Layer 8 (Metal 2)
            y_start = min(py, y_trunk)
            y_end = max(py, y_trunk)
            vert_path = gdspy.Rectangle((px - 0.2, y_start), (px + 0.2, y_end), layer=LAYER_METAL2)
            layout_cell.add(vert_path)
            
            # Via 1 at intersection (Layer 7)
            via = gdspy.Rectangle((px - 0.3, y_trunk - 0.3), (px + 0.3, y_trunk + 0.3), layer=LAYER_VIA1)
            layout_cell.add(via)
            
        routed_def_nets.append({
            'name': net_name,
            'pins': pins,
            'x1': min_x,
            'y1': y_trunk,
            'x2': max_x,
            'y2': y_trunk
        })

    # Save to GDS file
    print(f"[INFO] Writing GDSII file to {gds_output}...")
    lib.write_gds(gds_output)
    
    # 4. WRITE STRUCTURAL DEF FILE
    print(f"[INFO] Writing DEF file to {def_output}...")
    with open(def_output, 'w') as f:
        f.write(f"VERSION 5.8 ;\n")
        f.write(f"DESIGN z80_core ;\n")
        f.write(f"UNITS DISTANCE MICRONS 1000 ;\n")
        f.write(f"DIEAREA ( 0 0 ) ( 300000 300000 ) ;\n\n")
        
        f.write(f"COMPONENTS {len(placed_cells)} ;\n")
        for cname, info in placed_cells.items():
            # Convert microns to DEF DB units (1um = 1000 DB units)
            def_x = int(info['x'] * 1000)
            def_y = int(info['y'] * 1000)
            f.write(f"  - {cname} {info['type']} + PLACED ( {def_x} {def_y} ) N ;\n")
        f.write(f"END COMPONENTS\n\n")
        
        f.write(f"NETS {len(routed_def_nets)} ;\n")
        for rnet in routed_def_nets:
            f.write(f"  - {rnet['name']}\n")
            for pin in rnet['pins']:
                f.write(f"    ( {pin['cell']} {pin['pin']} )\n")
            # Write routing path info
            x1_db = int(rnet['x1'] * 1000)
            y1_db = int(rnet['y1'] * 1000)
            x2_db = int(rnet['x2'] * 1000)
            y2_db = int(rnet['y2'] * 1000)
            f.write(f"    + ROUTED METAL1 ( {x1_db} {y1_db} ) ( {x2_db} {y2_db} ) ;\n")
        f.write(f"END NETS\n\n")
        f.write(f"END DESIGN\n")
        
    print("SUCCESS: Physical layout automation loop finished successfully!")

if __name__ == "__main__":
    import sys
    # Defaults
    netlist = "synth_output.v"
    floorplan = "floorplan.cfg"
    gds_out = "z80_core.gds"
    def_out = "z80_core.def"
    
    if len(sys.argv) > 1: netlist = sys.argv[1]
    if len(sys.argv) > 2: floorplan = sys.argv[2]
    if len(sys.argv) > 3: gds_out = sys.argv[3]
    if len(sys.argv) > 4: def_out = sys.argv[4]
    
    generate_layout(netlist, floorplan, gds_out, def_out)
