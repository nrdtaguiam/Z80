# debug_vcd.py
import sys

def parse_vcd(vcd_path):
    with open(vcd_path, 'r') as f:
        lines = f.readlines()
        
    symbol_map = {}
    current_time = 0
    
    # First pass: find declarations
    in_header = True
    for line in lines:
        line = line.strip()
        if not line:
            continue
        if line.startswith('$var'):
            parts = line.split()
            # Format: $var type size symbol name [range] $end
            symbol = parts[3]
            name = parts[4]
            symbol_map[symbol] = name
        elif line.startswith('$enddefinitions'):
            in_header = False
            
    # Print variables we found
    print("Found signals:")
    for sym, name in symbol_map.items():
        print(f"  {sym} -> {name}")
        
    print("\nSignal transitions:")
    # Second pass: follow transitions
    values = {}
    for line in lines:
        line = line.strip()
        if not line:
            continue
        if line.startswith('#'):
            current_time = int(line[1:])
        else:
            # Check for value changes
            # Single bit change: 0symbol or 1symbol
            if line[0] in ['0', '1', 'x', 'z'] and len(line) > 1:
                val = line[0]
                sym = line[1:]
                if sym in symbol_map:
                    name = symbol_map[sym]
                    if name in ['sel_gp', 'sel_af', 'exx', 'ex_af', 'clk', 'rst_n']:
                        print(f"Time {current_time}: {name} -> {val}")
            # Vector change: b101010 symbol
            elif line.startswith('b'):
                parts = line.split()
                if len(parts) == 2:
                    val = parts[0][1:]
                    sym = parts[1]
                    if sym in symbol_map:
                        name = symbol_map[sym]
                        if any(x in name for x in ['reg_B', 'reg_A', 'r_B', 'r_A', 'state']):
                            print(f"Time {current_time}: {name} -> {val}")

if __name__ == '__main__':
    vcd_file = "simulation.vcd"
    if len(sys.argv) > 1:
        vcd_file = sys.argv[1]
    parse_vcd(vcd_file)
