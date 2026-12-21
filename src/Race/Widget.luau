-- The controls must not load the entire renderer to construct an input action.
return function(class,parent,props)
	local o=Instance.new(class)
	for k,v in props do o[k]=v end
	o.Parent=parent
	return o
end
